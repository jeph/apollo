package io.jeph.apollo.control

private const val MAX_CLOSE_NAMES = 5
private const val MIN_SIMILARITY = 0.4
private val MARKS = Regex("""\p{M}+|\p{Cf}+""")
private val SEPARATORS = Regex("""[^\p{L}\p{N}]+""")

interface NamedApp {
    /** The system's own name for it, which can tell apps of the same name apart. */
    val id: String

    /** The user sees the first one. */
    val names: List<String>
    val isApollo: Boolean
}

sealed interface AppMatch<out App : NamedApp> {
    data class Found<App : NamedApp>(val app: App) : AppMatch<App>

    data class Unclear(val closeNames: List<String>) : AppMatch<Nothing> {
        /** Tells what to ask for instead of [name]. */
        fun explain(name: String): String {
            val missing = "No single app matches \"$name\"."
            return if (closeNames.isEmpty()) {
                missing
            } else {
                "$missing Close: ${closeNames.joinToString()}."
            }
        }
    }
}

/** An app's id is a name here as well. */
fun <App : NamedApp> matchApp(name: String, apps: List<App>): AppMatch<App> {
    val wanted = folded(name)
    val named = apps.map { app -> app to app.names.map(::folded) }
    val words = wanted.split(' ')
    val matches = sequenceOf<(App, List<String>) -> Boolean>(
        { app, _ -> app.id == name.trim() },
        { _, names -> wanted in names },
        { _, names -> names.any { it.startsWith(wanted) } },
        { _, names -> names.any { it.split(' ').containsAll(words) } }
    ).map { rule -> named.filter { (app, names) -> rule(app, names) }.map { it.first } }
    val best = if (wanted.isEmpty()) null else matches.firstOrNull { it.isNotEmpty() }
    return best?.singleOrNull()?.let { AppMatch.Found(it) }
        ?: AppMatch.Unclear(namesOf(best ?: similar(wanted, named)))
}

private fun <App : NamedApp> similar(
    wanted: String,
    named: List<Pair<App, List<String>>>
): List<App> = named
    .map { (app, names) -> app to (names.maxOfOrNull { similarity(wanted, it) } ?: 0.0) }
    .filter { (_, similarity) -> similarity >= MIN_SIMILARITY }
    .sortedByDescending { (_, similarity) -> similarity }
    .map { (app, _) -> app }

private fun namesOf(apps: List<NamedApp>): List<String> {
    val shown = apps.map { it.names.firstOrNull() ?: it.id }
    val duplicates = shown.groupingBy { it }.eachCount().filterValues { it > 1 }.keys
    return apps.zip(shown) { app, name -> if (name in duplicates) app.id else name }
        .distinct()
        .take(MAX_CLOSE_NAMES)
}

private fun folded(text: String): String {
    val plain = MARKS.replace(decomposed(text), "")
    return SEPARATORS.replace(plain.lowercase(), " ").trim()
}

/** The share of letter pairs that both have, or 1 if one contains the other as whole words. */
private fun similarity(first: String, second: String): Double {
    val contained = " $first ".contains(" $second ") || " $second ".contains(" $first ")
    val firstPairs = first.windowed(2).toSet()
    val secondPairs = second.windowed(2).toSet()
    val pairs = firstPairs.size + secondPairs.size
    if (contained || pairs == 0) return if (contained) 1.0 else 0.0
    return 2.0 * firstPairs.intersect(secondPairs).size / pairs
}

package io.jeph.apollo.control

import java.text.Normalizer

private const val MAX_CLOSE_NAMES = 5
private const val MIN_SIMILARITY = 0.4
private val MARKS = Regex("""\p{M}+|\p{Cf}+""")
private val SEPARATORS = Regex("""[^\p{L}\p{N}]+""")

internal data class InstalledApp(val app: ControlledApp, val activity: String)

internal sealed interface AppMatch {
    data class Found(val app: InstalledApp) : AppMatch

    data class Unclear(val closeNames: List<String>) : AppMatch
}

/** Apps of the same name can be told apart by their package, which is a name here as well. */
internal fun matchApp(name: String, apps: List<InstalledApp>): AppMatch {
    val wanted = folded(name)
    val named = apps.map { it to folded(it.app.label) }
    val matches = sequenceOf<(InstalledApp, String) -> Boolean>(
        { app, _ -> app.app.packageName == name.trim() },
        { _, label -> label == wanted },
        { _, label -> label.startsWith(wanted) },
        { _, label -> label.split(' ').containsAll(wanted.split(' ')) }
    ).map { rule -> named.filter { (app, label) -> rule(app, label) }.map { it.first } }
    val best = if (wanted.isEmpty()) null else matches.firstOrNull { it.isNotEmpty() }
    return best?.singleOrNull()?.let(AppMatch::Found)
        ?: AppMatch.Unclear(namesOf(best ?: similar(wanted, named)))
}

private fun similar(wanted: String, named: List<Pair<InstalledApp, String>>): List<InstalledApp> =
    named.map { (app, label) -> app to similarity(wanted, label) }
        .filter { (_, similarity) -> similarity >= MIN_SIMILARITY }
        .sortedByDescending { (_, similarity) -> similarity }
        .map { (app, _) -> app }

private fun namesOf(apps: List<InstalledApp>): List<String> {
    val duplicates = apps.groupingBy { it.app.label }.eachCount().filterValues { it > 1 }.keys
    return apps.map { (app) -> if (app.label in duplicates) app.packageName else app.label }
        .distinct()
        .take(MAX_CLOSE_NAMES)
}

private fun folded(text: String): String {
    val plain = MARKS.replace(Normalizer.normalize(text, Normalizer.Form.NFKD), "")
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

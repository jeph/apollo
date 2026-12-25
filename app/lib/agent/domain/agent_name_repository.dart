/// Holds the name the user chose, or null for the default.
abstract interface class AgentNameRepository() {
  Future<String?> load();

  Future<void> save(String? name);
}

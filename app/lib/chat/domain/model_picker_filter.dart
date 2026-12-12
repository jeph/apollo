import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:meta/meta.dart';

@immutable
final class ModelPickerSearchMatch {
  const new({required this.provider, required this.model});

  final ChatModelPickerProvider provider;
  final ChatModelPickerModel model;

  bool get isCurrent => provider.isCurrent && model.isCurrent;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ModelPickerSearchMatch &&
            other.provider == provider &&
            other.model == model);
  }

  @override
  int get hashCode => Object.hash(provider, model);
}

@immutable
final class ModelPickerCrossProviderSearchResult {
  new({
    required List<ModelPickerSearchMatch> matches,
    required this.matchedProviderCount,
  }) : matches = List<ModelPickerSearchMatch>.unmodifiable(matches);

  const new empty() : matches = const [], matchedProviderCount = 0;

  final List<ModelPickerSearchMatch> matches;
  final int matchedProviderCount;

  bool get isEmpty => matches.isEmpty;
}

ModelPickerCrossProviderSearchResult searchModelPickerAcrossProviders(
  ChatModelPickerPrompt picker,
  String rawQuery,
) {
  final query = rawQuery.trim().toLowerCase();
  if (query.isEmpty) {
    return const ModelPickerCrossProviderSearchResult.empty();
  }

  final matches = <ModelPickerSearchMatch>[];
  var matchedProviders = 0;

  for (final provider in picker.providers) {
    final providerMatches =
        provider.name.toLowerCase().contains(query) ||
        provider.slug.toLowerCase().contains(query);
    var providerMatchCount = 0;
    for (final model in provider.models) {
      if (providerMatches || _modelMatchesQuery(model, query)) {
        matches.add(ModelPickerSearchMatch(provider: provider, model: model));
        providerMatchCount += 1;
      }
    }
    if (providerMatchCount > 0) {
      matchedProviders += 1;
    }
  }

  return ModelPickerCrossProviderSearchResult(
    matches: matches,
    matchedProviderCount: matchedProviders,
  );
}

List<ChatModelPickerModel> filterProviderModels(
  ChatModelPickerProvider provider,
  String rawQuery,
) {
  final query = rawQuery.trim().toLowerCase();
  if (query.isEmpty) {
    return provider.models;
  }
  return provider.models
      .where((model) => _modelMatchesQuery(model, query))
      .toList(growable: false);
}

String formatProviderModelCount(int count) {
  return count == 1 ? '1 model' : '$count models';
}

String formatCrossProviderSearchSummary(int modelCount, int providerCount) {
  final modelWord = modelCount == 1 ? 'model' : 'models';
  final providerWord = providerCount == 1 ? 'provider' : 'providers';
  return '$modelCount $modelWord in $providerCount $providerWord';
}

bool _modelMatchesQuery(ChatModelPickerModel model, String query) {
  return model.modelId.toLowerCase().contains(query) ||
      model.label.toLowerCase().contains(query);
}

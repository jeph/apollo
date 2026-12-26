import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/shared/wording.dart';

typedef ModelPickerSearchMatch = ({
  ChatModelPickerProvider provider,
  ChatModelPickerModel model,
});

List<ModelPickerSearchMatch> searchModelPickerAcrossProviders(
  ChatModelPickerPrompt picker,
  String rawQuery,
) {
  final query = rawQuery.trim().toLowerCase();
  final matches = <ModelPickerSearchMatch>[];
  for (final provider in picker.providers) {
    final isProviderMatch =
        provider.name.toLowerCase().contains(query) ||
        provider.slug.toLowerCase().contains(query);
    for (final model in provider.models) {
      if (isProviderMatch || _modelMatchesQuery(model, query)) {
        matches.add((provider: provider, model: model));
      }
    }
  }
  return matches;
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

String formatProviderModelCount(int count) => counted(count, 'model');

String formatCrossProviderSearchSummary(List<ModelPickerSearchMatch> matches) {
  final providers = {for (final match in matches) match.provider.slug};
  return '${counted(matches.length, 'model')} in '
      '${counted(providers.length, 'provider')}';
}

bool _modelMatchesQuery(ChatModelPickerModel model, String query) {
  return model.modelId.toLowerCase().contains(query);
}

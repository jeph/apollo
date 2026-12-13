import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/model_picker_filter.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:material_ui/material_ui.dart';

class ModelPickerPanel extends StatefulWidget {
  const new({
    required this.picker,
    required this.onRespond,
    this.isSubmitting = false,
    this.errorText,
    super.key,
  });

  final ChatModelPickerPrompt picker;
  final ChatPromptResponseHandler onRespond;
  final bool isSubmitting;
  final String? errorText;

  @override
  State<ModelPickerPanel> createState() => _ModelPickerPanelState();
}

class _ModelPickerPanelState extends State<ModelPickerPanel> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _customModelController = TextEditingController();
  String? _selectedProviderSlug;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_handleSearchChanged);
    _customModelController.addListener(_handleCustomModelChanged);
  }

  @override
  void didUpdateWidget(covariant ModelPickerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.picker != widget.picker) {
      final hasSelected =
          _selectedProviderSlug != null &&
          widget.picker.providers.any((p) => p.slug == _selectedProviderSlug);
      if (!hasSelected) {
        _selectedProviderSlug = null;
        _searchController.clear();
        _customModelController.clear();
      }
    }
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_handleSearchChanged)
      ..dispose();
    _customModelController
      ..removeListener(_handleCustomModelChanged)
      ..dispose();
    super.dispose();
  }

  void _handleSearchChanged() {
    final next = _searchController.text;
    if (next != _searchQuery) {
      setState(() => _searchQuery = next);
    }
  }

  void _handleCustomModelChanged() {
    setState(() {});
  }

  ChatModelPickerProvider? _resolveSelectedProvider() {
    final slug = _selectedProviderSlug;
    if (slug == null) {
      return null;
    }
    for (final provider in widget.picker.providers) {
      if (provider.slug == slug) {
        return provider;
      }
    }
    return null;
  }

  void _openProvider(ChatModelPickerProvider provider) {
    if (widget.isSubmitting) {
      return;
    }
    _searchController.clear();
    _customModelController.clear();
    setState(() {
      _selectedProviderSlug = provider.slug;
      _searchQuery = '';
    });
  }

  void _backToProviders() {
    if (widget.isSubmitting) {
      return;
    }
    _searchController.clear();
    _customModelController.clear();
    setState(() {
      _selectedProviderSlug = null;
      _searchQuery = '';
    });
  }

  Future<void> _selectModel({
    required String providerSlug,
    required String modelId,
  }) async {
    if (widget.isSubmitting) {
      return;
    }
    final trimmedModel = modelId.trim();
    if (trimmedModel.isEmpty) {
      return;
    }
    await widget.onRespond(
      ChatModelSelectionResponse(provider: providerSlug, modelId: trimmedModel),
    );
  }

  Future<void> _cancel() async {
    if (widget.isSubmitting) {
      return;
    }
    await widget.onRespond(const ChatCancelPromptResponse());
  }

  @override
  Widget build(BuildContext context) {
    final selectedProvider = _resolveSelectedProvider();
    final isProvidersStep = selectedProvider == null;
    final hasSearch = _searchQuery.trim().isNotEmpty;

    return Column(
      key: const ValueKey<String>('model-picker-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModelPickerHeader(
          showBack: !isProvidersStep,
          isSubmitting: widget.isSubmitting,
          onBack: _backToProviders,
          onCancel: () => unawaited(_cancel()),
        ),
        if (!isProvidersStep) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
            child: Text(
              selectedProvider.name,
              style: ApolloTypography.title(context.apolloColors).copyWith(
                fontSize: 19,
                height: 25 / 19,
                letterSpacing: -0.015 * 19,
              ),
            ),
          ),
          if (selectedProvider.planLine != null &&
              selectedProvider.planLine!.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                selectedProvider.planLine!.trim(),
                style: ApolloTypography.caption(context.apolloColors)
                    .copyWith(fontSize: 13.5, color: context.apolloColors.ink2),
              ),
            ),
          ],
        ],
        if (isProvidersStep || selectedProvider.models.isNotEmpty) ...[
          const SizedBox(height: 10),
          _MenuSearchField(
            key: ValueKey<String>(
              isProvidersStep
                  ? 'model-picker-search-all'
                  : 'model-picker-search-provider',
            ),
            controller: _searchController,
            placeholder: isProvidersStep
                ? 'Search providers and models'
                : "Search ${selectedProvider.name}'s models",
            enabled: !widget.isSubmitting,
          ),
        ],
        if (widget.errorText != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              widget.errorText!,
              style: ApolloTypography.caption(context.apolloColors)
                  .copyWith(color: context.apolloColors.alert),
            ),
          ),
        ],
        if (isProvidersStep && hasSearch)
          ..._buildCrossProviderSearchBody(context)
        else if (isProvidersStep)
          ..._buildProvidersBody(context)
        else
          ..._buildProviderModelsBody(context, selectedProvider),
      ],
    );
  }

  List<Widget> _buildProvidersBody(BuildContext context) {
    final currentModel = widget.picker.currentModel?.trim();
    final currentProviderName =
        widget.picker.currentProviderName?.trim() ??
        widget.picker.currentProvider?.trim();

    return [
      if (currentModel != null && currentModel.isNotEmpty) ...[
        const SizedBox(height: 10),
        _CurrentModelFactsLine(
          model: currentModel,
          providerName: currentProviderName,
        ),
      ],
      for (final provider in widget.picker.providers) ...[
        const SizedBox(height: 10),
        _ProviderOptionRow(
          key: ValueKey<String>('model-provider-${provider.slug}'),
          provider: provider,
          enabled: !widget.isSubmitting,
          onTap: () => _openProvider(provider),
        ),
      ],
    ];
  }

  List<Widget> _buildCrossProviderSearchBody(BuildContext context) {
    final colors = context.apolloColors;
    final result = searchModelPickerAcrossProviders(
      widget.picker,
      _searchQuery,
    );

    if (result.isEmpty) {
      return _emptySearchResults(colors);
    }

    return [
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
        child: Text(
          formatCrossProviderSearchSummary(
            result.matches.length,
            result.matchedProviderCount,
          ),
          key: const ValueKey<String>('model-search-summary'),
          style: ApolloTypography.rowValue(colors)
              .copyWith(fontSize: 14, height: 20 / 14, color: colors.ink2),
        ),
      ),
      for (final match in result.matches) ...[
        const SizedBox(height: 10),
        _ModelOptionRow(
          key: ValueKey<String>(
            'model-search-match-${match.provider.slug}-${match.model.modelId}',
          ),
          label: match.model.label,
          selected: match.isCurrent,
          metaText: _formatCrossProviderMeta(match),
          enabled: !widget.isSubmitting,
          onTap: () => unawaited(
            _selectModel(
              providerSlug: match.provider.slug,
              modelId: match.model.modelId,
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _emptySearchResults(ApolloColors colors) {
    return [
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Text(
          'No matching models',
          key: const ValueKey<String>('model-search-empty'),
          style: ApolloTypography.rowValue(colors)
              .copyWith(fontSize: 14, color: colors.ink2),
        ),
      ),
    ];
  }

  List<Widget> _buildProviderModelsBody(
    BuildContext context,
    ChatModelPickerProvider provider,
  ) {
    final colors = context.apolloColors;
    if (provider.models.isEmpty) {
      final hasCustomModel = _customModelController.text.trim().isNotEmpty;
      return [
        const SizedBox(height: 10),
        Container(
          constraints: const BoxConstraints(minHeight: 50),
          decoration: BoxDecoration(
            color: colors.popSunk,
            borderRadius: BorderRadius.circular(25),
          ),
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
          alignment: Alignment.centerLeft,
          child: TextField(
            key: const ValueKey<String>('model-picker-custom-input'),
            controller: _customModelController,
            enabled: !widget.isSubmitting,
            style: ApolloTypography.mono(colors)
                .copyWith(fontSize: 14, color: colors.ink),
            cursorColor: colors.accent,
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              hintText: 'Enter model name',
              hintStyle: ApolloTypography.rowValue(colors)
                  .copyWith(color: colors.ink3),
            ),
            onSubmitted: (_) => unawaited(
              _selectModel(
                providerSlug: provider.slug,
                modelId: _customModelController.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        PromptActionButton(
          key: const ValueKey<String>('model-picker-custom-submit'),
          label: 'Use model',
          style: ChatPromptActionStyle.primary,
          onPressed: !widget.isSubmitting && hasCustomModel
              ? () => unawaited(
                  _selectModel(
                    providerSlug: provider.slug,
                    modelId: _customModelController.text,
                  ),
                )
              : null,
        ),
      ];
    }

    final models = filterProviderModels(provider, _searchQuery);
    if (models.isEmpty) {
      return _emptySearchResults(colors);
    }

    return [
      for (final model in models) ...[
        const SizedBox(height: 10),
        _ModelOptionRow(
          key: ValueKey<String>('model-option-${model.modelId}'),
          label: model.label,
          selected: model.isCurrent,
          metaText: _formatModelMeta(model),
          enabled: !widget.isSubmitting,
          onTap: () => unawaited(
            _selectModel(providerSlug: provider.slug, modelId: model.modelId),
          ),
        ),
      ],
    ];
  }
}

String? _formatModelMeta(ChatModelPickerModel model) {
  final badge = model.usageBadge?.trim();
  final hasBadge = badge != null && badge.isNotEmpty;
  if (model.isCurrent && hasBadge) {
    return 'Current · $badge';
  }
  if (model.isCurrent) {
    return 'Current';
  }
  return hasBadge ? badge : null;
}

String _formatCrossProviderMeta(ModelPickerSearchMatch match) {
  final badge = match.model.usageBadge?.trim();
  if (badge != null && badge.isNotEmpty) {
    return '${match.provider.name} · $badge';
  }
  return match.provider.name;
}

class _ModelPickerHeader extends StatelessWidget {
  const new({
    required this.showBack,
    required this.isSubmitting,
    required this.onBack,
    required this.onCancel,
  });

  final bool showBack;
  final bool isSubmitting;
  final VoidCallback onBack;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          if (showBack)
            Semantics(
              button: true,
              enabled: !isSubmitting,
              label: 'Back to providers',
              child: ApolloInkWell(
                key: const ValueKey<String>('model-picker-back-button'),
                onTap: isSubmitting ? null : onBack,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 2, 6, 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: colors.ink2,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        'Providers',
                        style: ApolloTypography.sectionLabel(colors)
                            .copyWith(color: colors.ink2),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ApolloHermesDot(connected: true),
                const SizedBox(width: 8),
                Text(
                  'Model',
                  style: ApolloTypography.sectionLabel(colors)
                      .copyWith(color: colors.ink2),
                ),
              ],
            ),
          const Spacer(),
          PromptHeaderButton(
            key: const ValueKey<String>('model-picker-cancel-button'),
            label: 'Cancel',
            semanticLabel: 'Cancel model picker',
            onTap: isSubmitting ? null : onCancel,
          ),
        ],
      ),
    );
  }
}

class _MenuSearchField extends StatelessWidget {
  const new({
    required this.controller,
    required this.placeholder,
    required this.enabled,
    super.key,
  });

  final TextEditingController controller;
  final String placeholder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final hasText = controller.text.isNotEmpty;

    return Ink(
      height: 46,
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(23),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 18, color: colors.ink3),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              style: ApolloTypography.rowValue(colors)
                  .copyWith(fontSize: 15, color: colors.ink),
              cursorColor: colors.accent,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: placeholder,
                hintStyle: ApolloTypography.rowValue(colors)
                    .copyWith(fontSize: 15, color: colors.ink3),
              ),
            ),
          ),
          if (hasText)
            Semantics(
              button: true,
              label: 'Clear search',
              child: ApolloInkWell(
                key: const ValueKey<String>('model-picker-clear-search'),
                onTap: enabled ? controller.clear : null,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colors.ink2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CurrentModelFactsLine extends StatelessWidget {
  const new({required this.model, this.providerName});

  final String model;
  final String? providerName;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final baseStyle = ApolloTypography.rowValue(colors)
        .copyWith(fontSize: 14, height: 20 / 14, color: colors.ink2);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
      child: Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            const TextSpan(text: 'Current '),
            TextSpan(
              text: model,
              style: ApolloTypography.mono(colors).copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: colors.ink,
              ),
            ),
            if (providerName != null && providerName!.isNotEmpty) ...[
              const TextSpan(text: ' on '),
              TextSpan(
                text: providerName,
                style: baseStyle.copyWith(
                  fontWeight: FontWeight.w500,
                  color: colors.ink,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProviderOptionRow extends StatelessWidget {
  const new({
    required this.provider,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final ChatModelPickerProvider provider;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final countText = formatProviderModelCount(provider.displayModelCount);
    final metaText = provider.isCurrent ? 'Current · $countText' : countText;
    final planLine = provider.planLine?.trim();

    return PromptOptionRow(
      selected: provider.isCurrent,
      enabled: enabled,
      onTap: onTap,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                provider.name,
                style: ApolloTypography.body(colors).copyWith(
                  fontSize: 16,
                  height: 22 / 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (planLine != null && planLine.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  planLine,
                  style: ApolloTypography.caption(colors)
                      .copyWith(color: colors.ink2),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          metaText,
          style: ApolloTypography.sectionLabel(colors).copyWith(
            fontWeight: provider.isCurrent ? FontWeight.w600 : FontWeight.w400,
            color: provider.isCurrent ? colors.accent : colors.ink2,
          ),
        ),
        const SizedBox(width: 6),
        Icon(Icons.chevron_right_rounded, size: 18, color: colors.ink3),
      ],
    );
  }
}

class _ModelOptionRow extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.metaText,
    super.key,
  });

  final String label;
  final bool selected;
  final String? metaText;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;

    return PromptOptionRow(
      selected: selected,
      enabled: enabled,
      onTap: onTap,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ApolloTypography.mono(colors).copyWith(
              fontSize: 13.5,
              height: 20 / 13.5,
              fontWeight: FontWeight.w500,
              color: colors.ink,
            ),
          ),
        ),
        if (metaText != null && metaText!.isNotEmpty) ...[
          const SizedBox(width: 12),
          Text(
            metaText!,
            style: ApolloTypography.sectionLabel(colors).copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? colors.accent : colors.ink2,
            ),
          ),
        ],
      ],
    );
  }
}

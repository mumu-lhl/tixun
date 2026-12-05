part of "ai_settings_screen.dart";

extension _ApiSettingsFields on _AiSettingsScreenState {
  List<Widget> _apiFields(AppController c, ColorScheme colors) {
    return [
      const SizedBox(height: 16),
      TextField(
        controller: _base,
        onChanged: (_) {
          _mutate(() {
            _hasSavedKey = null;
            _resetBalance();
            _resetModels();
          });
          unawaited(_refreshKeyStatus());
          _scheduleSave();
        },
        enabled: !_working,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: "API Base URL",
          helperText: context.l10n.enterTheAPIPrefixChat,
        ),
      ),
      if (_kind == "tokenhub") ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key("tokenhub-mainland-chip"),
              label: Text(context.l10n.tokenHubMainlandEndpoint),
              selected:
                  _base.text.trim().replaceAll(RegExp(r"/+$"), "") ==
                  tokenHubDefaultBaseUrl,
              onSelected: _working
                  ? null
                  : (_) {
                      _mutate(() {
                        _base.text = tokenHubDefaultBaseUrl;
                        _hasSavedKey = null;
                        _resetBalance();
                        _resetModels();
                      });
                      unawaited(_refreshKeyStatus());
                      _scheduleSave();
                    },
            ),
            ChoiceChip(
              key: const Key("tokenhub-intl-chip"),
              label: Text(context.l10n.tokenHubIntlEndpoint),
              selected:
                  _base.text.trim().replaceAll(RegExp(r"/+$"), "") ==
                  tokenHubIntlBaseUrl,
              onSelected: _working
                  ? null
                  : (_) {
                      _mutate(() {
                        _base.text = tokenHubIntlBaseUrl;
                        _hasSavedKey = null;
                        _resetBalance();
                        _resetModels();
                      });
                      unawaited(_refreshKeyStatus());
                      _scheduleSave();
                    },
            ),
          ],
        ),
      ],
      const SizedBox(height: 16),
      if (_kind == "deepseek")
        AppSelectField<String>(
          key: const Key("model-selector"),
          initialValue:
              _AiSettingsScreenState._deepseekModels.contains(_model.text)
              ? _model.text
              : "deepseek-flash",
          decoration: InputDecoration(labelText: context.l10n.model),
          items: [
            DropdownMenuItem(
              value: "deepseek-flash",
              child: Text(
                context.l10n.deepSeekFlashSupportsImages,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem(
              value: "deepseek-v4-pro",
              child: Text(
                context.l10n.deepSeekV4ProTextOnly,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          onChanged: _working
              ? null
              : (model) {
                  _mutate(() {
                    _model.text = model!;
                    _vision = model == "deepseek-flash";
                  });
                  _scheduleSave();
                },
        )
      else ...[
        ..._modelCatalogFields(c, colors),
        const SizedBox(height: 12),
        TextField(
          key: const Key("model-id-input"),
          controller: _model,
          onChanged: (_) {
            _mutate(() {
              _reasoningLevels = null;
              _effort = AiOptions(_candidate()).preferredEffort;
            });
            _scheduleSave();
          },
          enabled: !_working,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: context.l10n.modelID,
            hintText: context.l10n.enterTheFullModelID,
          ),
        ),
      ],
      const SizedBox(height: 16),
      TextField(
        key: const Key("api-key"),
        controller: _key,
        onChanged: (_) {
          _mutate(() {
            _resetBalance();
            _resetModels();
          });
          _scheduleSave();
        },
        obscureText: !_keyVisible,
        enableSuggestions: false,
        autocorrect: false,
        enabled: !_working && !c.demo,
        decoration: InputDecoration(
          labelText: "API Key",
          hintText: context.l10n.leaveBlankToKeepThe,
          helperText: c.demo ? null : context.l10n.apiKeyUsesSecureStorage,
          helperMaxLines: 2,
          suffixIcon: IconButton(
            tooltip: (_keyVisible
                ? context.l10n.hideKey
                : context.l10n.showKey),
            onPressed: () => _mutate(() => _keyVisible = !_keyVisible),
            icon: Icon(
              _keyVisible
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
        ),
      ),
      if (!c.demo)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _hasSavedKey == null
                ? context.l10n.apiKeyStatusUnknown
                : _hasSavedKey!
                ? context.l10n.apiKeyAlreadySaved
                : context.l10n.apiKeyNotSaved,
            style: TextStyle(
              fontSize: 12,
              color: _hasSavedKey == true
                  ? colors.primary
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      if (!c.demo && _kind == "deepseek")
        ProviderBalancePanel(
          balance: _balance,
          loading: _balanceLoading,
          failure: _balanceFailure,
          onRefresh: _working || _balanceLoading ? null : _loadBalance,
        ),
      const SizedBox(height: 16),
      if (_kind == "compatible" || _kind == "tokenhub") ...[
        Text(context.l10n.enableSupportedModelFeatures),
        SwitchListTile(
          title: Text(context.l10n.supportsToolCalls),
          value: _supportsTools,
          onChanged: _working
              ? null
              : (v) {
                  _mutate(() => _supportsTools = v);
                  _scheduleSave();
                },
        ),
        SwitchListTile(
          title: Text(context.l10n.supportsImageInput),
          value: _vision,
          onChanged: _working
              ? null
              : (v) {
                  _mutate(() => _vision = v);
                  _scheduleSave();
                },
        ),
        SwitchListTile(
          title: Text(context.l10n.supportsReasoningEffort),
          value: _supportsThinking,
          onChanged: _working
              ? null
              : (v) {
                  _mutate(() {
                    _supportsThinking = v;
                    if (!v) _thinking = false;
                  });
                  _scheduleSave();
                },
        ),
      ],
      if (_supportsThinking) ...[
        SwitchListTile(
          title: Text(
            _kind == "deepseek"
                ? context.l10n.deepThinking
                : context.l10n.sendReasoningEffortParameter,
          ),
          subtitle: Text(
            context.l10n.defaultForConversationsWithoutAn,
            style: TextStyle(fontSize: 12),
          ),
          value: _thinking,
          onChanged: _working
              ? null
              : (v) {
                  _mutate(() => _thinking = v);
                  _scheduleSave();
                },
        ),
        if (_thinking)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AppSelectField<String>(
              key: const Key("api-effort-selector"),
              initialValue: _efforts.contains(_effort)
                  ? _effort
                  : _efforts.firstOrNull,
              decoration: InputDecoration(
                labelText: context.l10n.defaultReasoningEffort,
              ),
              items: [
                for (final level in _efforts)
                  DropdownMenuItem(
                    value: level,
                    child: Text(
                      reasoningEffortLabel(
                        context,
                        AiOptions(_candidate()),
                        level,
                      ),
                    ),
                  ),
              ],
              onChanged: _working
                  ? null
                  : (v) {
                      _mutate(() => _effort = v!);
                      _scheduleSave();
                    },
            ),
          ),
      ],
      const SizedBox(height: 16),
      TextField(
        controller: _maxContext,
        onChanged: (_) => _scheduleSave(),
        enabled: !_working,
        autocorrect: false,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: context.l10n.maxContextTokens,
          helperText: context.l10n.whenTheLimitIsExceeded,
          helperMaxLines: 3,
        ),
      ),
      const SizedBox(height: 16),
      if (_status != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(
            _statusText(_status!),
            style: TextStyle(color: _failure ? colors.error : colors.primary),
          ),
        ),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          OutlinedButton(
            onPressed: _working ? null : () => _perform(test: true),
            child: Text(context.l10n.testConnection),
          ),
          TextButton(
            onPressed: _working || c.demo
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(context.l10n.deleteTheSavedKey),
                        content: Text(context.l10n.thisDeletesTheKeySaved),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(context.l10n.cancel),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(context.l10n.deleteKey),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await _perform(remove: true);
                  },
            child: Text(context.l10n.deleteSavedKey),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        context.l10n.testingSendsAShortMessage,
        style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
      ),
    ];
  }

  List<Widget> _modelCatalogFields(AppController c, ColorScheme colors) {
    final models = _modelCatalog?.models ?? const <ProviderModelInfo>[];
    final currentId = _model.text.trim();
    ProviderModelInfo? selectedInfo;
    for (final m in models) {
      if (m.id == currentId) {
        selectedInfo = m;
        break;
      }
    }
    return [
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            key: const Key("fetch-models-button"),
            onPressed: _working || _modelsLoading || c.demo
                ? null
                : () => unawaited(_loadModels(refresh: true)),
            icon: _modelsLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 18),
            label: Text(
              _modelsLoading
                  ? context.l10n.fetchingModels
                  : _modelCatalog == null
                  ? context.l10n.fetchModels
                  : context.l10n.refreshModels,
            ),
          ),
          if (_modelCatalog != null)
            Text(
              context.l10n.modelCatalogCount(models.length),
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
        ],
      ),
      if (_modelsFailure != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            failureText(context.l10n, _modelsFailure!),
            style: TextStyle(fontSize: 12, color: colors.error),
          ),
        ),
      if (models.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppSelectField<String>(
          key: ValueKey(
            "fetched-models-${models.length}-${selectedInfo?.id ?? ''}",
          ),
          initialValue: selectedInfo?.id,
          decoration: InputDecoration(
            labelText: context.l10n.selectModelFromList,
          ),
          items: [
            for (final m in models)
              DropdownMenuItem(
                value: m.id,
                child: Text(
                  m.name == m.id ? m.id : "${m.name} (${m.id})",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _working
              ? null
              : (id) {
                  if (id == null) return;
                  for (final m in models) {
                    if (m.id == id) {
                      _selectFetchedModel(m);
                      break;
                    }
                  }
                },
        ),
      ],
      if (selectedInfo != null) ...[
        const SizedBox(height: 8),
        _modelCapabilitySummary(selectedInfo, colors),
      ],
    ];
  }

  Widget _modelCapabilitySummary(ProviderModelInfo info, ColorScheme colors) {
    final badges = <String>[
      if (info.supportsVision == true)
        context.l10n.modelSupportsVisionBadge
      else if (info.supportsVision == false)
        context.l10n.modelTextOnlyBadge,
      if (info.supportsThinking == true)
        context.l10n.modelSupportsThinkingBadge
      else if (info.supportsThinking == false)
        context.l10n.modelNoThinkingBadge,
      if (info.supportsTools == true)
        context.l10n.modelSupportsToolsBadge
      else if (info.supportsTools == false)
        context.l10n.modelNoToolsBadge,
      if (info.reasoningEfforts != null && info.reasoningEfforts!.isNotEmpty)
        info.reasoningEfforts!
            .map(
              (e) => reasoningEffortLabel(context, AiOptions(_candidate()), e),
            )
            .join(" / "),
      if (info.contextLength != null)
        context.l10n.modelContextLengthBadge(info.contextLength!),
    ];
    if (badges.isEmpty) {
      return Text(
        context.l10n.modelNoCapabilitiesAdvertised,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final label in badges)
          Chip(
            label: Text(label, style: const TextStyle(fontSize: 12)),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

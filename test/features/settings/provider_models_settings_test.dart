import "dart:io";

import "package:dio/dio.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tixun/app/app.dart";
import "package:tixun/app/controller.dart";
import "package:tixun/core/ai/chat_provider.dart";
import "package:tixun/core/ai/provider_models.dart";
import "package:tixun/core/database/database.dart";
import "package:tixun/core/platform/attachment_store.dart";
import "package:tixun/core/platform/key_store.dart";

import "../../support/chatgpt_fixture.dart";

class _ModelsController extends AppController {
  _ModelsController(Directory root)
    : super(
        AppDatabase.memory(),
        AttachmentStore(root),
        MemoryKeyStore(),
        MockChatProvider(),
      );

  int modelRequests = 0;
  bool returnCapabilities = false;

  late final modelsClient = ProviderModelsClient(
    client: Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = FixtureAdapter((options) {
        modelRequests++;
        if (returnCapabilities) {
          return fixtureJson({
            "object": "list",
            "data": [
              {
                "id": "qwen-vl-thinking",
                "name": "Qwen VL Thinking",
                "input_modalities": ["text", "image"],
                "supported_reasoning_levels": ["low", "high"],
                "supported_parameters": ["tools", "reasoning_effort"],
                "context_length": 131072,
              },
            ],
          });
        }
        return fixtureJson({
          "object": "list",
          "data": [
            {"id": "hy4", "name": "Hunyuan 4", "status": "online"},
            {"id": "hy4-flash", "name": "hy4-flash", "status": "online"},
          ],
        });
      }),
  );

  @override
  Future<ProviderModelCatalog?> cachedProviderModels(
    ProviderConfig candidate, {
    String? key,
  }) async {
    final typed = key?.trim() ?? "";
    final apiKey = typed.isNotEmpty
        ? typed
        : await keys.read(providerKeyId(candidate)) ?? "";
    if (apiKey.trim().isEmpty) return null;
    return modelsClient.cached(baseUrl: candidate.baseUrl, apiKey: apiKey);
  }

  @override
  Future<ProviderModelCatalog> providerModels(
    ProviderConfig candidate, {
    String? key,
    ProviderModelsClient? client,
    bool refresh = false,
  }) => super.providerModels(
    candidate,
    key: key,
    client: client ?? modelsClient,
    refresh: refresh,
  );
}

void main() {
  testWidgets(
    "TokenHub supports endpoint switching and fetching/refreshing models",
    (tester) async {
      late Directory root;
      late _ModelsController c;
      await tester.runAsync(() async {
        root = await Directory.systemTemp.createTemp("tokenhub-settings");
        c = _ModelsController(root);
        await c.initialize(seed: false);
      });
      final scope = ProviderContainer(
        overrides: [appControllerProvider.overrideWith((_) => c)],
      );
      addTearDown(() async {
        scope.dispose();
        await tester.runAsync(() async {
          await c.db.close();
          if (await root.exists()) await root.delete(recursive: true);
        });
      });

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: scope, child: const TixunApp()),
      );
      await tester.runAsync(() async {
        scope.read(routerProvider).go("/settings/ai");
      });
      await tester.pumpAndSettle();

      // Switch provider to TokenHub.
      await tester.ensureVisible(find.byKey(const Key("provider-selector")));
      await tester.tap(find.byKey(const Key("provider-selector")));
      await tester.pumpAndSettle();
      await tester.tap(find.text("腾讯云 TokenHub").last);
      await tester.pumpAndSettle();

      expect(find.text(tokenHubDefaultBaseUrl), findsOneWidget);

      // Switch to Singapore endpoint via chip.
      await tester.ensureVisible(find.byKey(const Key("tokenhub-intl-chip")));
      await tester.tap(find.byKey(const Key("tokenhub-intl-chip")));
      await tester.pumpAndSettle();
      expect(find.text(tokenHubIntlBaseUrl), findsOneWidget);

      // Enter API key and fetch models.
      await tester.ensureVisible(find.byKey(const Key("api-key")));
      await tester.enterText(find.byKey(const Key("api-key")), "th-key-1");
      await tester.ensureVisible(find.byKey(const Key("fetch-models-button")));
      await tester.tap(find.byKey(const Key("fetch-models-button")));
      await tester.pumpAndSettle();

      expect(c.modelRequests, 1);
      expect(find.text("已获取 2 个模型"), findsOneWidget);
      expect(find.text("hy4"), findsWidgets);

      // Refresh models explicitly.
      await tester.ensureVisible(find.byKey(const Key("fetch-models-button")));
      await tester.tap(find.byKey(const Key("fetch-models-button")));
      await tester.pumpAndSettle();
      expect(c.modelRequests, 2);

      // Wait for debounced auto-save to persist TokenHub config.
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(c.config.kind, "tokenhub");
      expect(c.config.baseUrl, tokenHubIntlBaseUrl);
      expect(c.config.model, "hy4");
    },
  );

  testWidgets(
    "OpenAI-compatible fetches models and applies advertised capabilities",
    (tester) async {
      late Directory root;
      late _ModelsController c;
      await tester.runAsync(() async {
        root = await Directory.systemTemp.createTemp("compatible-models");
        c = _ModelsController(root)..returnCapabilities = true;
        await c.initialize(seed: false);
      });
      final scope = ProviderContainer(
        overrides: [appControllerProvider.overrideWith((_) => c)],
      );
      addTearDown(() async {
        scope.dispose();
        await tester.runAsync(() async {
          await c.db.close();
          if (await root.exists()) await root.delete(recursive: true);
        });
      });

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: scope, child: const TixunApp()),
      );
      await tester.runAsync(() async {
        scope.read(routerProvider).go("/settings/ai");
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key("provider-selector")));
      await tester.tap(find.byKey(const Key("provider-selector")));
      await tester.pumpAndSettle();
      await tester.tap(find.text("OpenAI-compatible").last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key("api-key")));
      await tester.enterText(find.byKey(const Key("api-key")), "compat-key");
      await tester.ensureVisible(find.byKey(const Key("fetch-models-button")));
      await tester.tap(find.byKey(const Key("fetch-models-button")));
      await tester.pumpAndSettle();

      expect(find.text("已获取 1 个模型"), findsOneWidget);
      expect(find.text("支持图片"), findsOneWidget);
      expect(find.text("支持思考"), findsOneWidget);
      expect(find.text("支持工具"), findsOneWidget);
      expect(find.text("上下文 131072"), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(c.config.kind, "compatible");
      expect(c.config.model, "qwen-vl-thinking");
      expect(c.config.vision, true);
      expect(c.config.supportsTools, true);
      expect(c.config.supportsThinking, true);
      expect(c.maxContextTokens, 131072);
      expect(AiOptions(c.config).reasoningEfforts, ["low", "high"]);
    },
  );
}

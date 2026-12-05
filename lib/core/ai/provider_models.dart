/// Fetches and parses OpenAI-compatible `GET /models` catalogs, including
/// Tencent Cloud TokenHub and third-party compatible endpoints.
library;

import "dart:convert";

import "package:crypto/crypto.dart";
import "package:dio/dio.dart";

import "../l10n/app_error.dart";
import "account_query_cache.dart";
import "ai_options.dart";
import "ai_types.dart";

const tokenHubDefaultBaseUrl = "https://tokenhub.tencentcloudmaas.com/v1";
const tokenHubIntlBaseUrl = "https://tokenhub-intl.tencentcloudmaas.com/v1";

class ProviderModelInfo {
  const ProviderModelInfo({
    required this.id,
    required this.name,
    this.ownedBy,
    this.status,
    this.supportsVision,
    this.supportsThinking,
    this.supportsTools,
    this.reasoningEfforts,
    this.contextLength,
  });

  final String id;
  final String name;
  final String? ownedBy;
  final String? status;
  final bool? supportsVision;
  final bool? supportsThinking;
  final bool? supportsTools;
  final List<String>? reasoningEfforts;
  final int? contextLength;
}

class ProviderModelCatalog {
  ProviderModelCatalog({
    required List<ProviderModelInfo> models,
    required this.fetchedAt,
  }) : models = List.unmodifiable(models);

  final List<ProviderModelInfo> models;
  final DateTime fetchedAt;
}

class ProviderModelsClient {
  ProviderModelsClient({Dio? client})
    : _client =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
            ),
          );

  final Dio _client;
  final _cache = AccountQueryCache<ProviderModelCatalog>(
    (value) => value.fetchedAt,
  );

  Object _identity(String baseUrl, String apiKey) => (
    baseUrl.trim().replaceFirst(RegExp(r"/+$"), ""),
    sha256.convert(utf8.encode(apiKey.trim())).toString(),
  );

  ProviderModelCatalog? cached({
    required String baseUrl,
    required String apiKey,
  }) => _cache.peek(_identity(baseUrl, apiKey));

  Future<ProviderModelCatalog> fetchModels({
    required String baseUrl,
    required String apiKey,
    bool refresh = false,
  }) => _cache.load(
    _identity(baseUrl, apiKey),
    () => _fetch(baseUrl: baseUrl, apiKey: apiKey),
    refresh: refresh,
  );

  Future<ProviderModelCatalog> _fetch({
    required String baseUrl,
    required String apiKey,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const AiFailure.localized(
        AppErrorCode.saveAnAPIKeyIn,
        "请先在设置中保存 API Key，或开启离线 Mock。",
      );
    }
    final root = baseUrl.trim().replaceFirst(RegExp(r"/+$"), "");
    final uri = Uri.tryParse(root);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != "https" &&
            !(uri.scheme == "http" &&
                ["localhost", "127.0.0.1", "::1"].contains(uri.host)))) {
      throw const AiFailure.localized(
        AppErrorCode.useAnHTTPSAPIURL,
        "API 地址需为 HTTPS（本机测试可用 HTTP），不可包含密钥、查询参数或片段。",
      );
    }
    Response<dynamic> response;
    try {
      response = await _client.get<dynamic>(
        "$root/models",
        options: Options(
          headers: {
            "Authorization": "Bearer $key",
            "Accept": "application/json",
          },
          responseType: ResponseType.json,
          validateStatus: (_) => true,
        ),
      );
    } on DioException {
      throw const AiFailure.localized(
        AppErrorCode.theConnectionFailedOrThe,
        "网络连接失败或服务暂时不可用，请检查网络后重试。",
      );
    }
    final status = response.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AiFailure.localized(
        AppErrorCode.theAPIKeyIsInvalid,
        "API Key 无效或没有访问权限，请检查设置。",
      );
    }
    if (status == 429) {
      throw const AiFailure.localized(
        AppErrorCode.tooManyRequestsTryAgain,
        "请求过于频繁，请稍后重试。",
      );
    }
    if (status == 404) {
      throw const AiFailure.localized(
        AppErrorCode.theServiceDoesNotSupport,
        "模型或请求参数不被服务支持，请检查地址、模型与能力设置。",
      );
    }
    if (status < 200 || status >= 300) {
      throw const AiFailure.localized(
        AppErrorCode.theConnectionFailedOrThe,
        "网络连接失败或服务暂时不可用，请检查网络后重试。",
      );
    }
    return parseProviderModels(response.data);
  }
}

ProviderModelCatalog parseProviderModels(Object? data, {DateTime? now}) {
  if (data is! Map || data["data"] is! List) {
    throw const AiFailure.localized(
      AppErrorCode.couldNotLoadProviderModels,
      "无法解析模型列表，请检查 API 地址和权限。",
    );
  }
  final models = <ProviderModelInfo>[];
  final seen = <String>{};
  for (final row in data["data"] as List) {
    if (row is! Map) continue;
    final id = _trimmed(row["id"]);
    if (id.isEmpty || !seen.add(id)) continue;
    final status = _optionalTrimmed(row["status"]);
    final normalizedStatus = status?.toLowerCase();
    if (normalizedStatus == "offline" || normalizedStatus == "deleted") {
      continue;
    }
    final displayName = _optionalTrimmed(row["name"]) ??
        _optionalTrimmed(row["display_name"]) ??
        id;
    final reasoningEfforts = advertisedReasoningLevels(row);
    models.add(
      ProviderModelInfo(
        id: id,
        name: displayName,
        ownedBy: _optionalTrimmed(row["owned_by"]),
        status: status,
        supportsVision: _parseVision(row),
        supportsThinking: _parseThinking(row, reasoningEfforts),
        supportsTools: _parseTools(row),
        reasoningEfforts: reasoningEfforts,
        contextLength: _parseContextLength(row),
      ),
    );
  }
  return ProviderModelCatalog(
    models: models,
    fetchedAt: now ?? DateTime.now(),
  );
}

bool? _parseVision(Map row) {
  final caps = row["capabilities"];
  if (caps is Map) {
    final capVision = _firstBool(caps, const [
      "vision",
      "image_input",
      "supports_vision",
      "multimodal",
    ]);
    if (capVision != null) return capVision;
  }
  final direct = _firstBool(row, const ["supports_vision", "vision"]);
  if (direct != null) return direct;

  final arch = row["architecture"];
  final inputModalities =
      row["input_modalities"] ??
      (arch is Map ? arch["input_modalities"] : null);
  if (inputModalities is List) {
    return _listContainsAny(inputModalities, const ["image", "vision"]);
  }
  final modalities = row["modalities"];
  if (modalities is List) {
    return _listContainsAny(modalities, const ["image", "vision"]);
  }
  if (modalities is Map && modalities["input"] is List) {
    return _listContainsAny(
      modalities["input"] as List,
      const ["image", "vision"],
    );
  }
  if (arch is Map && arch["modality"] is String) {
    final modality = (arch["modality"] as String).toLowerCase();
    final inputSide = modality.split("->").first;
    return inputSide.contains("image") || inputSide.contains("vision");
  }
  return null;
}

bool? _parseThinking(Map row, List<String>? reasoningEfforts) {
  final caps = row["capabilities"];
  if (caps is Map) {
    final capThinking = _firstBool(caps, const [
      "reasoning",
      "thinking",
      "supports_reasoning",
      "supports_thinking",
    ]);
    if (capThinking != null) return capThinking;
  }
  final direct = _firstBool(row, const [
    "supports_thinking",
    "supports_reasoning",
    "thinking",
    "reasoning",
  ]);
  if (direct != null) return direct;

  if (reasoningEfforts != null) {
    return reasoningEfforts.isNotEmpty;
  }
  final params = row["supported_parameters"];
  if (params is List && params.isNotEmpty) {
    return _listContainsAny(params, const [
      "reasoning",
      "reasoning_effort",
      "include_reasoning",
    ]);
  }
  return null;
}

bool? _parseTools(Map row) {
  final caps = row["capabilities"];
  if (caps is Map) {
    final capTools = _firstBool(caps, const [
      "tools",
      "function_calling",
      "supports_tools",
      "supports_function_calling",
      "tool_use",
    ]);
    if (capTools != null) return capTools;
  }
  final direct = _firstBool(row, const [
    "supports_tools",
    "supports_function_calling",
  ]);
  if (direct != null) return direct;

  final params = row["supported_parameters"];
  if (params is List && params.isNotEmpty) {
    return _listContainsAny(params, const ["tools", "tool_choice"]);
  }
  return null;
}

int? _parseContextLength(Map row) {
  for (final key in const [
    "context_length",
    "context_window",
    "max_context_length",
    "max_input_tokens",
  ]) {
    final value = row[key];
    if (value is num && value > 0) return value.toInt();
  }
  return null;
}

bool? _firstBool(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is bool) return value;
  }
  return null;
}

bool _listContainsAny(List items, List<String> targets) {
  for (final item in items) {
    if (item is String && targets.contains(item.toLowerCase())) return true;
  }
  return false;
}

String _trimmed(Object? value) => value is String ? value.trim() : "";

String? _optionalTrimmed(Object? value) {
  final text = _trimmed(value);
  return text.isEmpty ? null : text;
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bridge/core_api.dart' as core;

/// 可注入的元数据提供方与自定义 API 桥接门面，便于组件测试无需真实 Rust FFI。
class EnrichProvidersGateway {
  const EnrichProvidersGateway();

  Future<List<core.EnrichProviderInfoDto>> listProvidersStatus() =>
      core.enrichProvidersStatus();

  Future<void> saveProviderPrefs({
    required String kind,
    required List<String> disabledIds,
    required List<String> orderIds,
  }) => core.saveEnrichProviderPrefs(
    kind: kind,
    disabledIds: disabledIds,
    orderIds: orderIds,
  );

  Future<void> saveProviderKey({
    required String providerId,
    required String secret,
  }) => core.saveEnrichProviderKey(providerId: providerId, secret: secret);

  Future<void> deleteProviderKey({required String providerId}) =>
      core.deleteEnrichProviderKey(providerId: providerId);

  Future<List<core.CustomEnrichApiDto>> listCustomApis() =>
      core.listCustomEnrichApis();

  Future<core.CustomEnrichApiDto> upsertCustomApi({
    required core.CustomEnrichApiDto config,
    String? secret,
  }) => core.upsertCustomEnrichApi(config: config, secret: secret);

  Future<void> deleteCustomApi({required String id}) =>
      core.deleteCustomEnrichApi(id: id);

  Future<core.EnrichProviderTestResultDto> testProvider({
    required String providerId,
    required String kind,
    required String title,
    required String artist,
    String? album,
  }) => core.testEnrichProvider(
    providerId: providerId,
    kind: kind,
    title: title,
    artist: artist,
    album: album,
  );

  void resetCircuitBreakers() => core.resetEnrichCircuitBreakers();
}

final enrichProvidersGatewayProvider = Provider<EnrichProvidersGateway>(
  (_) => const EnrichProvidersGateway(),
);

final enrichProvidersStatusProvider =
    FutureProvider.autoDispose<List<core.EnrichProviderInfoDto>>(
      (ref) => ref.watch(enrichProvidersGatewayProvider).listProvidersStatus(),
    );

final customEnrichApisProvider =
    FutureProvider.autoDispose<List<core.CustomEnrichApiDto>>(
      (ref) => ref.watch(enrichProvidersGatewayProvider).listCustomApis(),
    );

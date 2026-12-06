/// Cloud copies of saves (OFF-07, M3). iCloud comes later; for now saves stay on the device.
abstract interface class CloudSave {
  bool get available;

  Future<void> upload(String worldId, String text);

  Future<String?> download(String worldId);
}

class NoCloudSave implements CloudSave {
  const NoCloudSave();

  @override
  bool get available => false;

  @override
  Future<void> upload(String worldId, String text) async {}

  @override
  Future<String?> download(String worldId) async => null;
}

/// In-app purchases (MON-08, M4).
abstract interface class Purchases {
  bool get available;
}

class NoPurchases implements Purchases {
  const NoPurchases();

  @override
  bool get available => false;
}

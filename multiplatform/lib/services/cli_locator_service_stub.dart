import 'cli_locator_service.dart';

Future<CliInstallInfo> locateBundledCliImpl() async => const CliInstallInfo(
      status: CliInstallStatus.webUnsupported,
    );

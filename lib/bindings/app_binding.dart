import 'package:get/get.dart';
import 'package:altman_totp/services/totp_service.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';

import '../modules/login/controllers/login_controller.dart';
import '../modules/login/repositories/auth_repository.dart';
import '../modules/plugin/services/plugin_palette_cache.dart';
import '../modules/search/services/search_keyword_hints_service.dart';

class AppBinding extends Bindings {
  @override
  void dependencies() {
    Get.put(TotpService(), permanent: true);
    Get.put(ServerApiVersionService(), permanent: true);
    Get.put(AuthRepository(), permanent: true);
    Get.put(LoginController(), permanent: true);
    GetInstance()
      ..lazyPut(() => PluginPaletteCache(), permanent: true)
      ..lazyPut(() => SearchKeywordHintsService(), permanent: true);
  }
}

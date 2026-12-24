import { hapTasks, OhosHapContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';
import { hvigor, HvigorNode, HvigorPlugin } from '@ohos/hvigor';

/**
 * `-p interceptMetaKeys=true` declares the permission that lets a remote desktop receive
 * Meta combinations (Meta+C, Meta+Tab, ...) before HarmonyOS acts on them.
 *
 * It is a restricted permission: a HAP declaring it installs only when its signing profile
 * lists it under `allowed-acls` (error 9568289 otherwise). So it stays off by default, and
 * published HAPs can still be self-signed with an ordinary profile. Without it the app
 * works as before and those combinations stay with the system.
 */
function interceptMetaKeysPlugin(): HvigorPlugin {
  return {
    pluginId: 'rcInterceptMetaKeys',
    apply(node: HvigorNode): void {
      if (String(hvigor.getParameter().getExtParam('interceptMetaKeys')) !== 'true') {
        return;
      }
      const context = node.getContext(OhosPluginId.OHOS_HAP_PLUGIN) as OhosHapContext;
      const moduleJson = context.getModuleJsonOpt();
      moduleJson.module.requestPermissions = [
        ...(moduleJson.module.requestPermissions ?? []),
        { name: 'ohos.permission.INTERCEPT_INPUT_EVENT' },
      ];
      context.setModuleJsonOpt(moduleJson);
    },
  };
}

export default {
  system: hapTasks,
  plugins: [interceptMetaKeysPlugin()]
};

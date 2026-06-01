import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { execFileSync } from 'child_process';
import * as path from 'path';

// DevEco's standard HAP packaging does NOT bundle hnp/*.hnp. This custom task
// re-packs the HAP (via app_packing_tool.jar --hnp-path) AFTER PackageHap and
// BEFORE SignHap, so the aria2 HNP gets included and then signed together.
// See platform/tools/repack-hap-with-hnp.ps1 and electron/hnp/arm64-v8a/aria2.hnp.
const repackHapWithHnpPlugin = {
  pluginId: 'motrix.repack-hap-with-hnp',
  apply(node) {
    node.registerTask({
      name: 'RepackHapWithHnp',
      dependencies: ['default@PackageHap'],
      postDependencies: ['default@SignHap'],
      run: (context) => {
        const modulePath = context.modulePath.toString();
        const projectRoot = path.resolve(modulePath, '..');
        const scriptPath = path.resolve(projectRoot, 'tools', 'repack-hap-with-hnp.ps1');
        const sdkHome = process.env.DEVECO_SDK_HOME || 'D:\\Softwares\\DevEco_Studio\\sdk';

        execFileSync('powershell.exe', [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptPath,
          '-ModuleName',
          context.moduleName,
          '-TargetName',
          'default',
          '-SdkHome',
          sdkHome,
          '-InPlace'
        ], {
          cwd: projectRoot,
          stdio: 'inherit'
        });
      }
    });
  }
};

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [repackHapWithHnpPlugin]
}

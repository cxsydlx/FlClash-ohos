import { FlutterAbility, FlutterEngine, MethodCall, MethodChannel, MethodResult, MethodCallHandler } from '@ohos/flutter_ohos';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { vpnExtension } from '@kit.NetworkKit';
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';

export default class EntryAbility extends FlutterAbility implements MethodCallHandler {
  private channel?: MethodChannel;

  configureFlutterEngine(engine: FlutterEngine): void {
    super.configureFlutterEngine(engine);
    GeneratedPluginRegistrant.registerWith(engine);
    this.channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), 'flclash/ohos');
    this.channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.dispatch(call, result).catch((e: Error) => result.error('ohos', e.message, null));
  }

  private async dispatch(call: MethodCall, result: MethodResult): Promise<void> {
    const want: Want = { bundleName: this.context.abilityInfo.bundleName, abilityName: 'FlClashVpn' };
    switch (call.method) {
      case 'home':
        result.success(this.context.filesDir);
        return;
      case 'start':
        await vpnExtension.startVpnExtensionAbility(want);
        result.success(null);
        return;
      case 'stop':
        await vpnExtension.stopVpnExtensionAbility(want);
        result.success(null);
        return;
      case 'pick':
        const uris = await new picker.DocumentViewPicker(this.context).select({maxSelectNumber: 1});
        if (uris.length === 0) {
          result.success(null);
          return;
        }
        const input = await fs.open(uris[0], fs.OpenMode.READ_ONLY);
        try {
          if ((await fs.stat(input.fd)).size > 33554432) throw new Error('文件超过 32 MB');
          const dest = this.context.cacheDir + '/import.yaml';
          await fs.copyFile(input.fd, dest);
          result.success(dest);
        } finally {
          await fs.close(input);
        }
        return;
      case 'openAppGallery':
        await this.context.startAbility({
          action: 'ohos.want.action.appdetail',
          uri: 'store://appgallery.huawei.com/app/detail?id=' + this.context.abilityInfo.bundleName,
        });
        result.success(null);
        return;
      case 'exitApp':
        await (this.context as common.UIAbilityContext).terminateSelf();
        result.success(null);
        return;
      default:
        result.notImplemented();
    }
  }
}

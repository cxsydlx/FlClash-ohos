# FlClash 0.9.7 鸿蒙 ARM64 版

项目使用 Flutter 3.50.0 的 OpenHarmony 适配版和 Dart 3.14。打开 DevEco Studio 时请选择本目录下的 `ohos`，包名为 `com.flclash.ohos`，支持手机及平板。

## 运行

在当前目录打开已切换到 Flutter-OH、JDK 21 和 DevEco CLI 的 PowerShell。请先用 `flutter --version` 核对 SDK。

```powershell
./tool/prepare_core.ps1
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build hap --debug
```

在 DevEco Studio 的 File → Project Structure → Signing Configs 为当前设备配置自动调试签名并点击 Apply。请勿提交本地签名材料。完成后重新构建，确认生成 signed.hap。连接单台已开启调试的设备后执行以下命令。

```powershell
hdc list targets
hdc install ohos/entry/build/default/outputs/default/entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.flclash.ohos
```

## 运行方式和验证范围

- 正式入口 `lib/main.dart` 使用原版 Flutter 0.9.7 页面，默认中文、深色、橙色，主题可在工具页更换。SQLite 保存配置记录，应用私有目录保存配置原文、设置和运行配置。
- `tool/prepare_core.ps1` 校验同级目录 `../concord-ohos-dist/arm64-v8a` 中的目标架构及 SHA-256，按 SONAME 复制到 `ohos/entry/libs/arm64-v8a/libconcord.so`。更换内核后重新执行该脚本。
- 首次启动的“本地直连”仅用于检查策略和路由，不含远程代理。可在配置页面导入 YAML 或订阅，选中配置后再点启动。关闭 VPN 时使用应用进程内的 Concord 混合代理端口。开启 VPN 后启动 HarmonyOS VPN 扩展，系统授权由设备用户确认。扩展内核通过应用私有 Unix 套接字接受控制，排除应用自身以避免流量环路。
- 当前隧道仅配置 IPv4，未验证 IPv6 路由。订阅中的外部控制器、额外监听端口和 TUN 不会直接启用。导入前请确认来源可信。脚本、加密配置、扫码、备份分享以及所有高级选项与原版的一致性尚未完成验证。
- 独立演示入口为 `lib/main_demo.dart`，用 `flutter build hap --debug -t lib/main_demo.dart` 单独构建。演示使用内存数据，不启动内核。两种构建包名相同。
- 本机测试覆盖配置过滤、认证与分帧、正式会话的 SQLite 持久化和启停顺序，以及演示页面流程。会话测试以测试端响应 RPC，不启动真实 VPN。调试产物位于 `ohos/entry/build/default/outputs/default/`，unsigned.hap 需先配置签名并重新构建。

## 真机验收

1. 连接手机或平板并检查调试授权。启动签名包，确认无“模拟”标记，首次进入为停止状态。
2. 关闭 VPN，启动本地直连，检查策略组、日志、停止、重复启动。更改主题和导入配置后重启应用，检查保存结果。
3. 确认允许改变网络后再开启 VPN。检查系统授权、其他应用的 IPv4 访问、DNS、流量、节点切换、锁屏恢复及系统侧撤销。停止后确认系统 VPN 已断开。
4. 若失败，检查 `hdc shell hilog` 中的 Concord、Flutter 和扩展错误。不要分享订阅密钥、配置原文或应用私有目录中的 vpn.key。

## 源码来源

[FlClash v0.9.7](https://github.com/chen08209/FlClash/tree/v0.9.7) 对应提交 `d488ab617865816df06690b39a98f5a14c9b7f46`。Prism UI 使用此版本指定的 `c661c8040033daac613f12e8bedae0f4d061e69f`。原项目许可证见 LICENSE。项目内的 material_ui 1.14.0、cupertino_ui 1.1.8 和 Prism UI 已补充鸿蒙平台分支。保留 native 的 Dart 类型以兼容页面引用，禁用了原生构建钩子，未引入 Concord 子模块。

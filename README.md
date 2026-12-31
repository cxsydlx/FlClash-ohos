# FlClash OHOS

面向 HarmonyOS 的 FlClash 移植工程：`app/` 是 Flutter / ArkTS 客户端，`third_party/sqlite/` 是编译鸿蒙 SQLite 动态库所用的源码。项目沿用 FlClash 的 GPL-3.0 许可证，许可证见 `app/LICENSE`。

- 客户端仓库：<https://github.com/cxsydlx/FlClash-ohos>
- 内核仓库：<https://github.com/cxsydlx/concord-ohos>
- 上游 FlClash v0.9.7：对应提交 `d488ab617865816df06690b39a98f5a14c9b7f46`

## 构建前准备

1. 配置 Flutter-OH、JDK 21 与 DevEco CLI 环境（项目说明里使用的是 Flutter 3.50.0 的 OpenHarmony 适配版）。
2. 从 `cxsydlx/concord-ohos` 取得或构建 `arm64-v8a/libconcord.so`，放到本仓库同级 `concord-ohos-dist/arm64-v8a/` 后运行 `app/tool/prepare_core.ps1`；该脚本会校验目标架构和 SHA-256 并复制到 `app/ohos/entry/libs/`（该 .so 属于构建产物，不纳入仓库）。
3. 复制 `app/ohos/build-profile.json5.example` 为 `app/ohos/build-profile.json5`，在 DevEco Studio 中打开 `app/ohos` 并为 `com.flclash.ohos` 配置自动调试签名；发布签名和证书不要提交。
4. 按 `app/README.md` 执行 `flutter pub get`、`flutter test`、`flutter build hap --debug`。详细运行方式和真机验收步骤见 `app/README.md`。

## 目录说明

- `app/`：Flutter 页面、Dart 会话层、鸿蒙工程 `app/ohos/`、测试与构建脚本。
- `app/ohos/entry/libs/*/libsqlite3.so`：预编译的鸿蒙 SQLite 动态库，可用 `app/tool/build_sqlite_ohos.ps1` 从 `third_party/sqlite` 重建。
- `third_party/sqlite/`：SQLite 源码。
- 本地的 `key/`、`app/ohos/.sign/`、`app/ohos/build-profile.json5`、`dist/`、`concord/`、`concord-ohos-dist/`、参考目录和构建缓存均由 `.gitignore` 排除，不进入版本库。

## 许可证

FlClash 以 GPL-3.0 发布，本移植工程保留原项目的许可证与版权声明。分发或上架前请遵守 GPL-3.0，并注意 FlClash 名称、图标与上游项目的关系。

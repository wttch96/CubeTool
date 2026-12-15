# CubeTool 魔方 iOS 项目说明

## 打包 IPA：排除 macOS 隐藏文件

- 从设备版（`iphoneos`）的构建产物复制到全新的临时 `Payload/`，只放 `CubeTool.app`。不要使用 Finder「压缩」，也不要直接打包旧目录。优先用 Python `zipfile` 从干净文件清单归档；若用 macOS 复制工具，明确关闭资源分叉／扩展属性复制，并过滤归档路径。`zip -X` 不能删除已经存在的隐藏文件。
- 在归档时**按每一级路径名**排除 `.DS_Store`、`._*`（AppleDouble，例如 `Payload/._CubeTool.app`）、`__MACOSX` 和其他点号开头的隐藏条目。不要更改真实 App 二进制、资源或签名文件。存在 `._*.app` 时，安装器可能把它误识别成另一个 App，报 `The app is in an invalid format`；文件能下载或 ZIP 能打开都不代表可以安装。
- 每次更新源清单之前，对**最终 IPA**运行下方预检。预检失败就停止发布并重新打包，不要绕过校验。发布后从 AltStore 源的实际下载地址完整下载，比对本地与公网 SHA-256，并核对源上列出的 Build 号和大小。
- AltStore 发布只更新魔方自己的版本条目和 IPA。保留历史包，不改归位的清单或安装包。

### IPA 发布预检

把路径替换为实际生成的 IPA：

```bash
IPA=/path/to/CubeTool.ipa
python3 - "$IPA" "CubeTool" "com.wttch.CubeTool" <<'PY'
import plistlib, stat, sys
from pathlib import PurePosixPath
from zipfile import ZipFile

ipa, app, bundle_id = sys.argv[1:]
root = f"Payload/{app}.app/"
with ZipFile(ipa) as z:
    names = z.namelist()
    paths = [PurePosixPath(n) for n in names]
    hidden = [str(p) for p in paths
              if any(c == "__MACOSX" or c.startswith(".") for c in p.parts)]
    if hidden:
        raise SystemExit("拒绝发布：IPA 含隐藏条目：" + ", ".join(hidden))
    if len(names) != len(set(paths)) or z.testzip() is not None:
        raise SystemExit("拒绝发布：IPA 有重复路径或 ZIP 完整性校验失败")
    if any(p.parts[:1] != ("Payload",) for p in paths):
        raise SystemExit("拒绝发布：IPA 顶层只应包含 Payload/")
    children = {p.parts[1] for p in paths if len(p.parts) > 1}
    if children != {app + ".app"}:
        raise SystemExit("拒绝发布：Payload 下应只有预期的 App")
    info = plistlib.loads(z.read(root + "Info.plist"))
    if (info.get("CFBundleIdentifier") != bundle_id
            or info.get("CFBundlePackageType") != "APPL"
            or info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]):
        raise SystemExit("拒绝发布：Bundle ID、包类型或设备平台不符")
    binary = z.getinfo(root + info["CFBundleExecutable"])
    if binary.file_size == 0 or not binary.external_attr >> 16 & stat.S_IXUSR:
        raise SystemExit("拒绝发布：主程序为空或无执行权限")
    print(f"IPA 预检通过：{bundle_id} Build {info['CFBundleVersion']}")
PY
shasum -a 256 "$IPA"
```

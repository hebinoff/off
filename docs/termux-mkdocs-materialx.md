# 在 Android 手机上部署 mkdocs-materialx 文档站：一次完整的踩坑记录

> 目标：在一台 Android 手机上跑起 MkDocs + MaterialX 文档站，并让局域网内其他设备访问。

## 结论先行

| 方案 | 可行性 | 原因 |
|---|---|---|
| Zensical | ❌ 不可行 | Rust 扩展，PyPI 无 Android wheel，源码编译风险高 |
| mkdocs-materialx（直接 `pip install`） | ❌ 失败 | 硬依赖 `pagefind[extended]`，其二进制无 Android 包 |
| mkdocs-materialx（`--no-deps` + lunr） | ✅ 可行 | 纯 Python 外壳，只被一个二进制依赖卡住 |
| mkdocs-materialx（完全关闭搜索） | ✅ 最省事 | 不加载 pagefind，零原生依赖 |

最终采用的形态：**Termux + materialx 主题 + 无搜索 + 局域网访问**。

## 环境

| 项 | 值 |
|---|---|
| 设备 | Huawei MAR-AL00 |
| 系统 | Android 10（SDK 29） |
| 内核 | 4.14.116，aarch64 |
| CPU / 内存 | 2 核 / 5.7 GB |
| 终端 | Termux（prefix `/data/data/com.termux/files/usr`） |
| 软件源 | `mirror.quantum5.ca/termux/termux-main` |

## 一、前置：先把 SSH 接进来

手机上操作不如电脑顺手，所以先解决远程接入。

### 坑 1：`CANNOT LINK EXECUTABLE "sshd": library "libcrypto.so.4" not found`

**现象**：`sshd` 完全起不来。

**原因**：OpenSSL 4.0 在 2026 年 4 月发布，soname 从 `libcrypto.so.3` 升到 `libcrypto.so.4`。只升级了 `openssh` 而没升级 `openssl`，就出现"半升级"——二进制要 4.x，系统里只有 3.x。

**解法**：

```bash
pkg update && pkg upgrade -y
pkg install -y --reinstall openssl openssh
```

验证：`sshd -T | grep -i password` 能正常输出即表示链接通过。

> ⚠️ 不要用软链接 `ln -s libcrypto.so.3 libcrypto.so.4` 糊弄。链接器能过，运行时会崩在 `cannot locate symbol`，问题更难查。

### 坑 2：`sshd: no hostkeys available -- exiting.`

**现象**：库的问题解决后，sshd 启动即退出。

**原因**：`$PREFIX/etc/ssh/` 下没有主机密钥。Termux 的 openssh 包安装时**不会**自动生成。

**解法**：

```bash
ssh-keygen -A      # 大写 A = 生成所有缺失类型
sshd
```

注意：密钥一旦生成就别删，删了重建会让客户端报 `HOST KEY VERIFICATION FAILED`。

### 坑 3：连接间歇性超时

**现象**：`ping` 通、TCP 8022 却超时，过一会儿又恢复。

**原因**：手机息屏后 Wi-Fi 进入省电，SYN 包被丢弃。

**解法**：

```bash
termux-wake-lock
```

并在系统设置里关闭 Termux 的电池优化。脚本里对 SSH 做 3–5 次重试即可。

## 二、选型：为什么放弃 Zensical

Zensical 是 Material for MkDocs 团队的新项目，Rust + Python 混合。查 PyPI 实际发布物：

```
zensical-0.1.6-cp311-abi3-macosx_10_12_x86_64.whl
zensical-0.1.6-cp311-abi3-macosx_11_0_arm64.whl
zensical-0.1.6-cp311-abi3-manylinux2014_aarch64.whl
zensical-0.1.6-cp311-abi3-manylinux2014_x86_64.whl
zensical-0.1.6-cp311-abi3-musllinux_1_2_aarch64.whl
zensical-0.1.6-cp311-abi3-musllinux_1_2_x86_64.whl
zensical-0.1.6-cp311-abi3-win_amd64.whl
zensical-0.1.6-cp311-abi3-win_arm64.whl
zensical-0.1.6.tar.gz
```

9 个发布物，覆盖 glibc / musl / macOS / Windows，**没有 Android（Bionic）目标**。Termux 的平台标签是 `linux_aarch64`，manylinux 与 musllinux 都不匹配，只会回落到 sdist。

而 sdist 要用 `maturin` 编 Rust 扩展，依赖 `oxc_*`（JS 解析器）、`resvg`（SVG 渲染）、`icu_*`（国际化）——2 核手机上编译预计 40 分钟到 2 小时，且这些 crate 未针对 Bionic 验证。性价比太低。

## 三、materialx 的安装

`mkdocs-materialx` 本体是纯 Python（`py3-none-any`），问题只在依赖链。

### 坑 4：`pagefind-bin-extended` 没有 Android 包

```
mkdocs-materialx 依赖 pagefind[extended]
  └── pagefind-bin-extended 1.6.0 发布物：
      macosx_12_0_arm64 / macosx_12_0_x86_64
      manylinux_2_17_aarch64.manylinux2014_aarch64.musllinux_1_1_aarch64
      manylinux_2_12_x86_64 / musllinux_1_1_x86_64
      win_amd64 / win_arm64
```

全是二进制 wheel，**连 sdist 都没有**，无法现场编译。于是：

```
ERROR: No matching distribution found for pagefind-bin-extended
```

### 解法：拆开装

关键洞察在源码里：`pagefind/service/__init__.py` 的二进制查找是**懒加载**的——

```python
def get_executable() -> Optional[Path]:
    ...
class PagefindService:
    def __init__(self):
        self._bin = _must_get_executable()   # 只有实例化时才找二进制
```

也就是说 `import pagefind.index` 根本不需要二进制。装那个 10 KB 的纯 Python 外壳就够了：

```bash
pip install --no-deps mkdocs-materialx

pip install \
  "babel>=2.16" "backrefs>=5.7.post1" "colorama>=0.4" "jinja2>=3.1" \
  "markdown>=3.2" "mkdocs-document-dates==3.9.0" \
  "mkdocs-material-extensions>=1.3" "mkdocs<=1.6.1,>=1.6" \
  "paginate>=0.5" "properdocs>=1.6.5" "pygments>=2.16" \
  "pymdown-extensions>=10.2" "requests>=2.30" "pagefind>=1.5.2,<2"
```

注意最后一项是 `pagefind`，**不带 `[extended]`**。

### 坑 5（最大的坑）：不写 `plugins:` ≠ 关闭搜索

我一开始以为删掉 `plugins` 配置就等于关掉搜索。结果构建直接失败：

```
File ".../material/plugins/search/providers/pagefind.py", line 80
File ".../pagefind/service/__init__.py", line 68
    raise FileNotFoundError("Could not find pagefind binary")
```

**原因**：MkDocs 在没有 `plugins` 键时会自动启用内置 `search` 插件，而 materialx 把它替换成了自己的 pagefind 版本。而且 `providers/__init__.py` 是**无条件**导入 `PagefindProvider` 的，所以即使把 provider 改成 `lunr`，模块加载仍然要求 `pagefind` 包存在。

**解法**：显式声明空列表。

```yaml
plugins: []        # 空列表 = 真正不加载任何插件
```

这样既不需要 pagefind 二进制，也不生成搜索索引。

### 坑 6：pyyaml 需要现场编译

`mkdocs` 依赖 `pyyaml`，而 PyPI 上没有 cp314 的 Android wheel，pip 只能拿 sdist 编译。

意外的是**编译成功了**，产出 `pyyaml-6.0.5-cp314-cp314-android_24_arm64_v8a.whl`。说明 Termux 的编译链是完整的（python 包自带 clang 运行时）。但代价是：将来 Python 升大版本需要重编。

## 四、搭建站点

### 坑 7：Android 10 的 SELinux 让你看不到端口

`netstat -tln | grep 8000` 显示无监听，但服务明明起来了。

**原因**：Android 10 禁止 `untrusted_app` 读取 `/proc/net/tcp`：

```
grep: /proc/net/tcp: Permission denied
```

**解法**：别信手机上的 netstat，从另一台机器 `curl` 验证。

### 坑 8：`pkill -f "mkdocs serve"` 会杀掉自己

**现象**：命令返回空、SSH 会话直接断开。

**原因**：`pkill -f` 匹配的是完整命令行。而执行脚本的 shell，其命令行里就包含 `pkill -f "mkdocs serve"` 和 `nohup mkdocs serve` 这些文本——于是把自己也匹配上了。

**解法**：不要在同一段脚本里既写 kill 又写启动。改用：

```bash
cd ~/site
setsid nohup mkdocs serve -a 0.0.0.0:8000 > ~/serve.log 2>&1 < /dev/null &
```

`setsid` 让进程脱离会话，SSH 断开也不会被 SIGHUP 带走。

### 坑 9：代理的 fake-ip 让所有请求返回 000

**现象**：`curl` 任何 HTTPS 都是 `000`，但 `ping` 网关正常。

**原因**：手机开着 TUN 模式的代理，DNS 被劫持成 fake-ip（`pypi.org` 解析到 `28.0.0.30`），隧道接口 `tun0` 建起来了但流量没真正出去。

**解法**：在代理 App 里切换节点 / 重连，直到 `curl -o /dev/null -w "%{http_code}" https://pypi.org/simple/` 返回 200。

## 五、最终的配置

```yaml
site_name: 我的文档
site_url: http://192.168.110.183:8000/
theme:
  name: materialx          # 注意是 materialx，不是 material
  language: zh
  palette:
    scheme: slate          # 深色底
    primary: black         # 主色黑
    accent: deep orange
  features:
    - navigation.top
    - navigation.instant
plugins: []                # 彻底关闭搜索
```

构建与访问：

```bash
cd ~/site
mkdocs build               # 约 3.6 秒
setsid nohup mkdocs serve -a 0.0.0.0:8000 > ~/serve.log 2>&1 &
```

## 六、验证结果

| 检查项 | 结果 |
|---|---|
| `mkdocs build` | 退出码 0，3.63 秒 |
| 配色 | HTML 含 `data-md-color-scheme="slate"`、`data-md-color-primary="black"` |
| 搜索 | HTML 无 `md-search` 组件，无 `search_index.json` |
| 局域网 | 从另一台机器请求首页返回 200（12276 字节，0.16 秒） |

## 附录：版本清单

```
python                 3.14.10
pip                    26.3.1
mkdocs                 1.6.1
mkdocs-materialx       10.2.3
properdocs             1.6.7
pagefind               1.6.0   （纯外壳，无二进制）
pyyaml                 6.0.5   （本地编译 android wheel）
watchdog               7.1.1
backrefs               8.3.2
babel                  2.19.0
pymdown-extensions     14.0
markdown               3.11.4
```

## 总结

在 Android 上跑 Python 生态的文档工具，真正的门槛不是 Python 本身，而是**二进制依赖**。判断一个包能不能装，先看两件事：

1. PyPI 的发布物里有没有 `linux_aarch64` 或 android 标签的 wheel；
2. 依赖树里有没有带原生二进制的包（Rust/C 扩展、Node 工具、独立可执行文件）。

只要这两项都干净，剩下的就是纯 Python，Termux 完全够用。反过来，像 pagefind 这种"必须有个二进制"的依赖，要么找到纯 Python 的降级路径，要么退到 proot 的 glibc 环境。

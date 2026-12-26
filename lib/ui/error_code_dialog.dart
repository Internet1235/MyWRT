import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;
import '../data/app_logger.dart';
import 'dashboard_chrome.dart';

import 'package:maofan_router/ui/language.dart';

/// Category of an OpenWrt / MyWRT error code.
enum ErrorCodeCategory { jsonRpc, ubus, http, generic }

/// Structured Chinese diagnostic explanation for a MyWRT / OpenWrt error code.
class ErrorCodeHint {
  const ErrorCodeHint({
    required this.code,
    required this.codeLabel,
    required this.category,
    required this.title,
    required this.summary,
    required this.causes,
    required this.suggestions,
  });

  final int code;
  final String codeLabel;
  final ErrorCodeCategory category;
  final String title;
  final String summary;
  final List<String> causes;
  final List<String> suggestions;

  static final RegExp _jsonRpcNegRe = RegExp(r'(?:^|[^\d-])(-32\d{3})(?!\d)');
  static final RegExp _jsonRpcUnsignedRe = RegExp(
    r'(?:错误码|错误代码|报错|code|err(?:or)?)\s*[:：=]?\s*(32\d{3})(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _ubusRe = RegExp(
    r'ubus\s*(?:返回错误码|错误码|status|code)?\s*[:：=]?\s*([1-9])(?=\b|[^\d])',
    caseSensitive: false,
  );
  static final RegExp _httpRe = RegExp(
    r'HTTP[^\d\n]{0,18}\(?([45]\d{2})\)?(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _explicitCodeRe = RegExp(
    r'(?:错误码|错误代码)\s*[:：=]?\s*(-?\d{1,5})(?!\d)',
  );

  /// Parses [message] (or [explicitCode]) and returns a diagnostic hint if a
  /// recognizable error code is present; returns `null` for plain text notices
  /// without error codes.
  static ErrorCodeHint? resolve(String message, {int? explicitCode}) {
    final trimmed = message.trim();
    if (explicitCode != null) {
      return _fromCode(
        explicitCode,
        category: _inferCategory(explicitCode),
        message: trimmed,
      );
    }
    if (trimmed.isEmpty) return null;

    final negMatch = _jsonRpcNegRe.firstMatch(trimmed);
    if (negMatch != null) {
      final code = int.tryParse(negMatch.group(1)!);
      if (code != null) {
        return _fromCode(
          code,
          category: ErrorCodeCategory.jsonRpc,
          message: trimmed,
        );
      }
    }

    final unsignedRpcMatch = _jsonRpcUnsignedRe.firstMatch(trimmed);
    if (unsignedRpcMatch != null) {
      final raw = int.tryParse(unsignedRpcMatch.group(1)!);
      if (raw != null) {
        return _fromCode(
          -raw,
          category: ErrorCodeCategory.jsonRpc,
          message: trimmed,
        );
      }
    }

    final ubusMatch = _ubusRe.firstMatch(trimmed);
    if (ubusMatch != null) {
      final code = int.tryParse(ubusMatch.group(1)!);
      if (code != null) {
        return _fromCode(
          code,
          category: ErrorCodeCategory.ubus,
          message: trimmed,
        );
      }
    }

    final httpMatch = _httpRe.firstMatch(trimmed);
    if (httpMatch != null) {
      final code = int.tryParse(httpMatch.group(1)!);
      if (code != null) {
        return _fromCode(
          code,
          category: ErrorCodeCategory.http,
          message: trimmed,
        );
      }
    }

    final explicitMatch = _explicitCodeRe.firstMatch(trimmed);
    if (explicitMatch != null) {
      final code = int.tryParse(explicitMatch.group(1)!);
      if (code != null) {
        final normalized = (code >= 32000 && code <= 32768) ? -code : code;
        return _fromCode(
          normalized,
          category: _inferCategory(normalized),
          message: trimmed,
        );
      }
    }

    return null;
  }

  static ErrorCodeCategory _inferCategory(int code) {
    if (code <= -32000 && code >= -32768) return ErrorCodeCategory.jsonRpc;
    if (code >= 400 && code <= 599) return ErrorCodeCategory.http;
    if (code >= 1 && code <= 9) return ErrorCodeCategory.ubus;
    return ErrorCodeCategory.generic;
  }

  static bool _mentionsMaoFan(String msg) {
    final lower = msg.toLowerCase();
    return lower.contains('maofan') || msg.contains('猫饭');
  }

  static bool _mentionsAcl(String msg) {
    final lower = msg.toLowerCase();
    return lower.contains('rpcd') ||
        lower.contains('acl') ||
        msg.contains('未授权') ||
        msg.contains('权限不足');
  }

  static ErrorCodeHint _fromCode(
    int code, {
    required ErrorCodeCategory category,
    required String message,
  }) {
    if (category == ErrorCodeCategory.jsonRpc) {
      return _jsonRpcHint(code, message);
    }
    if (category == ErrorCodeCategory.ubus) {
      return _ubusHint(code, message);
    }
    if (category == ErrorCodeCategory.http) {
      return _httpHint(code);
    }
    return ErrorCodeHint(
      code: code,
      codeLabel: tr("错误码 {0}", [code]),
      category: ErrorCodeCategory.generic,
      title: tr("路由器返回异常代码"),
      summary: tr("路由器接口返回了错误代码 {0}，当前操作未能完成。", [code]),
      causes: [
        tr("目标服务尚未就绪或路由器返回了非预期状态"),
        tr("当前固件或插件版本与请求参数存在差异"),
      ],
      suggestions: [
        tr("稍等片刻后重试操作，或下拉刷新状态"),
        tr("检查路由器对应服务是否正常运行，必要时重启 rpcd"),
      ],
    );
  }

  static ErrorCodeHint _jsonRpcHint(int code, String message) {
    final isMaofan = _mentionsMaoFan(message);
    final isAcl = _mentionsAcl(message);

    return switch (code) {
      -32000 => isMaofan
          ? ErrorCodeHint(
              code: -32000,
              codeLabel: '-32000',
              category: ErrorCodeCategory.jsonRpc,
              title: tr("未找到 MaoFan 接口对象"),
              summary:
                  tr("OpenWrt uBus 返回错误码 -32000（Object not found），路由器未注册 maofan RPC 接口。"),
              causes: [
                tr("路由器尚未安装 luci-app-maofan 插件，或安装不完整"),
                tr("刚安装/升级 MaoFan 后，rpcd 服务尚未重新加载接口脚本"),
                tr("当前登录的不是安装了 MaoFan 的目标路由器地址"),
              ],
              suggestions: [
                tr("确认路由器已安装并启用最新版 luci-app-maofan 插件"),
                tr("通过 SSH 执行 /etc/init.d/rpcd restart && /etc/init.d/uhttpd restart 后重试"),
                tr("在路由器终端运行 ubus list maofan 确认接口是否已正常注册"),
              ],
            )
          : ErrorCodeHint(
              code: -32000,
              codeLabel: '-32000',
              category: ErrorCodeCategory.jsonRpc,
              title: tr("未找到 uBus 接口对象"),
              summary:
                  tr("OpenWrt uBus 返回错误码 -32000（Object not found），请求的后端服务对象在路由器上不存在或未就绪。"),
              causes: [
                tr("路由器未安装 luci-app-maofan 或当前功能对应的插件（如 OpenClash、UPnP 等）"),
                tr("路由器刚重启或更新插件，rpcd / uhttpd 尚未重新注册该 uBus 接口"),
                tr("当前固件精简了对应系统模块，未暴露此 RPC 接口"),
              ],
              suggestions: [
                tr("确认路由器已安装并启用 luci-app-maofan 及当前页面对应的插件"),
                tr("在路由器 SSH 执行 /etc/init.d/rpcd restart && /etc/init.d/uhttpd restart 后重试"),
                tr("如仅在某个子功能触发，可检查该插件是否在路由器上正常运行"),
              ],
            ),
      -32001 => ErrorCodeHint(
        code: -32001,
        codeLabel: '-32001',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("无效的 RPC 命令"),
        summary: tr("路由器 uhttpd-mod-ubus 无法识别当前 JSON-RPC 调用命令。"),
        causes: [
          tr("路由器 uhttpd-mod-ubus 版本较旧或配置异常"),
          tr("中间代理或反代改写了 /ubus 请求体"),
        ],
        suggestions: [
          tr("建议直接通过局域网地址连接路由器，避免经过多层反向代理"),
          tr("检查路由器 uhttpd 与 uhttpd-mod-ubus 是否正常工作"),
        ],
      ),
      -32002 => isAcl
          ? ErrorCodeHint(
              code: -32002,
              codeLabel: '-32002',
              category: ErrorCodeCategory.jsonRpc,
              title: tr("rpcd 接口权限被拒绝"),
              summary:
                  tr("路由器 uBus 返回错误码 -32002（Access denied），当前账号的 rpcd ACL 规则未授权该操作。"),
              causes: [
                tr("固件的 rpcd ACL 策略限制了直接通过 uBus 执行此接口或读写文件"),
                tr("未配置 SSH 登录凭据，无法自动启用 SSH 回退通道"),
                tr("使用的非 root 管理员账号缺少相应接口权限"),
              ],
              suggestions: [
                tr("在“路由器管理 -> 编辑路由器”中补充 SSH 密码或私钥，启用 SSH 回退"),
                tr("确认使用 root 账号登录，并检查 /usr/share/rpcd/acl.d/ 权限配置"),
                tr("重启 rpcd 服务（/etc/init.d/rpcd restart）后再试"),
              ],
            )
          : ErrorCodeHint(
              code: -32002,
              codeLabel: '-32002',
              category: ErrorCodeCategory.jsonRpc,
              title: tr("访问被拒绝或会话已失效"),
              summary:
                  tr("路由器返回错误码 -32002（Access denied），登录会话已过期、账号密码错误或接口权限受限。"),
              causes: [
                tr("路由器管理员账号或密码填写不正确"),
                tr("登录会话超时失效，或路由器重启导致旧会话被清空"),
                tr("当前固件的 rpcd ACL 未授权访问该 uBus 接口"),
              ],
              suggestions: [
                tr("核对路由器账号（通常为 root）与管理员密码后重新连接"),
                tr("若已成功登录但在特定操作报此错误，请在路由器设置中配置 SSH 凭据"),
                tr("检查路由器时间与 rpcd 服务状态是否正常"),
              ],
            ),
      -32003 => ErrorCodeHint(
        code: -32003,
        codeLabel: '-32003',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("RPC 参数无效"),
        summary: tr("路由器拒绝了本次请求的调用参数（错误码 -32003）。"),
        causes: [
          tr("提交的配置字段包含路由器不接受的格式或空值"),
          tr("路由器端插件版本较旧，尚未支持该参数字段"),
        ],
        suggestions: [
          tr("检查表单输入项（如 IP、端口、路径、名称）格式是否正确"),
          tr("将路由器端 luci-app-maofan 更新到最新版本后重试"),
        ],
      ),
      -32600 => ErrorCodeHint(
        code: -32600,
        codeLabel: '-32600',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("JSON-RPC 请求格式异常"),
        summary: tr("路由器认为收到的 JSON-RPC 请求结构不合法（错误码 -32600）。"),
        causes: [
          tr("网络传输异常或反向代理修改了请求内容"),
          tr("目标地址并非标准 OpenWrt /ubus 服务接口"),
        ],
        suggestions: [
          tr("核对路由器地址、协议（HTTP/HTTPS）与端口号是否正确"),
          tr("尝试直连路由器内网 IP 后重试"),
        ],
      ),
      -32601 => ErrorCodeHint(
        code: -32601,
        codeLabel: '-32601',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("路由器不支持此接口方法"),
        summary:
            tr("路由器返回错误码 -32601（Method not found），目标接口存在但缺少当前请求的方法。"),
        causes: [
          tr("路由器端的 luci-app-maofan 或对应插件版本过旧，缺少新接口"),
          tr("固件版本差异导致部分 uBus 方法名称不同"),
        ],
        suggestions: [
          tr("前往“设置”或路由器端升级 luci-app-maofan 至最新版本"),
          tr("升级后执行 /etc/init.d/rpcd restart 使新接口生效"),
        ],
      ),
      -32602 => ErrorCodeHint(
        code: -32602,
        codeLabel: '-32602',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("RPC 请求参数校验失败"),
        summary: tr("路由器端方法拒绝了本次传入的参数类型或字段（错误码 -32602）。"),
        causes: [
          tr("提交的配置项值类型或范围不符合 OpenWrt 接口要求"),
          tr("路由器端插件版本与当前 MyWRT 客户端版本不匹配"),
        ],
        suggestions: [
          tr("核对刚填写的配置值是否有非法字符或超出范围"),
          tr("确保 MyWRT 与路由器端 luci-app-maofan 均为最新版本"),
        ],
      ),
      -32603 => ErrorCodeHint(
        code: -32603,
        codeLabel: '-32603',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("路由器 uBus 内部错误"),
        summary: tr("路由器服务端在处理该请求时发生了内部异常（错误码 -32603）。"),
        causes: [
          tr("路由器内存不足、存储空间已满（overlay 已满）或系统负载过高"),
          tr("rpcd 后台脚本执行崩溃或配置文件损坏"),
        ],
        suggestions: [
          tr("检查路由器剩余内存与磁盘空间，清理日志或无用软件包"),
          tr("执行 /etc/init.d/rpcd restart，或查看路由器系统日志定位具体脚本报错"),
        ],
      ),
      -32700 => ErrorCodeHint(
        code: -32700,
        codeLabel: '-32700',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("路由器 JSON 解析失败"),
        summary: tr("路由器在解析请求数据时出现语法错误（错误码 -32700）。"),
        causes: [
          tr("提交内容中包含异常控制字符或请求在传输中被截断"),
          tr("网络不稳定或代理层截断了 POST 请求体"),
        ],
        suggestions: [
          tr("检查输入内容中是否包含特殊不可见字符后重试"),
          tr("检查网络连接稳定性，避免通过不稳定链路传输大配置"),
        ],
      ),
      _ => ErrorCodeHint(
        code: code,
        codeLabel: '$code',
        category: ErrorCodeCategory.jsonRpc,
        title: tr("JSON-RPC 调用异常"),
        summary: tr("路由器 uBus JSON-RPC 返回了错误代码 {0}。", [code]),
        causes: [
          tr("路由器端 uBus 接口未就绪、权限不足或插件版本不匹配"),
          tr("rpcd / uhttpd 服务出现异常状态"),
        ],
        suggestions: [
          tr("确认路由器已安装最新版 luci-app-maofan 插件"),
          tr("尝试重启路由器 rpcd 与 uhttpd 服务后重新操作"),
        ],
      ),
    };
  }

  static ErrorCodeHint _ubusHint(int code, String message) {
    final isMaofan = _mentionsMaoFan(message);
    return switch (code) {
      1 => ErrorCodeHint(
        code: 1,
        codeLabel: 'ubus 1',
        category: ErrorCodeCategory.ubus,
        title: tr("无效的 uBus 命令"),
        summary: tr("OpenWrt uBus 返回状态码 1（Invalid command），路由器无法识别该调用。"),
        causes: [tr("插件或固件版本不兼容当前调用命令")],
        suggestions: [tr("更新路由器端 luci-app-maofan 插件后重试")],
      ),
      2 => ErrorCodeHint(
        code: 2,
        codeLabel: 'ubus 2',
        category: ErrorCodeCategory.ubus,
        title: tr("uBus 参数格式无效"),
        summary: tr("OpenWrt uBus 返回状态码 2（Invalid argument），参数未通过校验。"),
        causes: [tr("输入值格式不合法，或接口参数定义与当前插件版本不一致")],
        suggestions: [tr("检查输入项格式并确认客户端与插件版本匹配")],
      ),
      3 => ErrorCodeHint(
        code: 3,
        codeLabel: 'ubus 3',
        category: ErrorCodeCategory.ubus,
        title: isMaofan ? tr("MaoFan 接口方法缺失") : tr("路由器不支持此 uBus 方法"),
        summary: tr("OpenWrt uBus 返回状态码 3（Method not found），目标对象中不存在该方法。"),
        causes: [
          tr("路由器端 luci-app-maofan 插件版本较旧或安装不完整"),
          tr("当前固件未启用对应子功能模块"),
        ],
        suggestions: [
          tr("升级路由器上的 luci-app-maofan 插件至最新版本"),
          tr("重启 rpcd 服务（/etc/init.d/rpcd restart）后重试"),
        ],
      ),
      4 => isMaofan
          ? ErrorCodeHint(
              code: 4,
              codeLabel: 'ubus 4',
              category: ErrorCodeCategory.ubus,
              title: tr("未检测到 MaoFan 插件"),
              summary: tr("OpenWrt uBus 返回状态码 4（Not found），未找到 maofan 接口对象。"),
              causes: [
                tr("路由器尚未安装 luci-app-maofan 插件"),
                tr("刚安装插件后未重启 rpcd / uhttpd 服务"),
              ],
              suggestions: [
                tr("请在 OpenWrt 路由器上安装 luci-app-maofan 插件"),
                tr("安装后执行 /etc/init.d/rpcd restart && /etc/init.d/uhttpd restart"),
              ],
            )
          : ErrorCodeHint(
              code: 4,
              codeLabel: 'ubus 4',
              category: ErrorCodeCategory.ubus,
              title: tr("目标对象或配置项不存在"),
              summary: tr("OpenWrt uBus 返回状态码 4（Not found），请求的接口、UCI 配置或文件不存在。"),
              causes: [
                tr("对应功能插件未安装或尚未初始化配置文件"),
                tr("所请求的 UCI 配置节或文件路径已被删除"),
              ],
              suggestions: [
                tr("先下拉刷新页面同步路由器最新状态"),
                tr("确认对应插件已在路由器上安装并生成配置文件"),
              ],
            ),
      5 => ErrorCodeHint(
        code: 5,
        codeLabel: 'ubus 5',
        category: ErrorCodeCategory.ubus,
        title: tr("路由器未返回目标数据"),
        summary: tr("OpenWrt uBus 返回状态码 5（No data），接口执行成功但没有数据返回。"),
        causes: [tr("目标服务当前处于停止状态或暂无可展示的数据")],
        suggestions: [tr("确认对应服务已启动，稍后刷新再试")],
      ),
      6 => ErrorCodeHint(
        code: 6,
        codeLabel: 'ubus 6',
        category: ErrorCodeCategory.ubus,
        title: tr("访问权限不足或会话过期"),
        summary: tr("OpenWrt uBus 返回状态码 6（Permission denied），操作被 rpcd 权限策略拒绝。"),
        causes: [
          tr("登录账号密码错误或会话已过期"),
          tr("当前固件的 rpcd ACL 未放行该 uBus 方法或文件路径"),
        ],
        suggestions: [
          tr("核对路由器账号密码，重新登录验证"),
          tr("在“编辑路由器”中配置 SSH 密码或私钥，以便在 ACL 受限时自动回退 SSH"),
        ],
      ),
      7 => ErrorCodeHint(
        code: 7,
        codeLabel: 'ubus 7',
        category: ErrorCodeCategory.ubus,
        title: tr("路由器执行超时"),
        summary: tr("OpenWrt uBus 返回状态码 7（Timeout），路由器后台处理未在限定时间内完成。"),
        causes: [
          tr("路由器 CPU 负载过高，或正在执行耗时的网络/软件包操作"),
          tr("目标服务无响应或网络链路抖动"),
        ],
        suggestions: [
          tr("等待几秒后重试，避免连续重复点击操作"),
          tr("查看路由器 CPU / 内存占用，确认后台服务是否卡死"),
        ],
      ),
      _ => ErrorCodeHint(
        code: code,
        codeLabel: 'ubus $code',
        category: ErrorCodeCategory.ubus,
        title: tr("uBus 执行异常"),
        summary: tr("路由器 uBus 返回状态码 {0}，当前请求未能成功完成。", [code]),
        causes: [tr("路由器服务状态异常或接口返回错误")],
        suggestions: [tr("稍后重试，必要时检查路由器系统日志并重启 rpcd")],
      ),
    };
  }

  static ErrorCodeHint _httpHint(int code) {
    return switch (code) {
      401 => ErrorCodeHint(
        code: 401,
        codeLabel: 'HTTP 401',
        category: ErrorCodeCategory.http,
        title: tr("Web 身份认证未通过"),
        summary: tr("路由器 Web 服务返回 HTTP 401，拒绝了当前访问请求。"),
        causes: [tr("路由器前置反代或 Web 服务启用了额外认证")],
        suggestions: [tr("核对路由器登录凭据，或改用局域网直连地址访问")],
      ),
      403 => ErrorCodeHint(
        code: 403,
        codeLabel: 'HTTP 403',
        category: ErrorCodeCategory.http,
        title: tr("路由器拒绝访问 /ubus"),
        summary: tr("路由器 Web 服务返回 HTTP 403（Forbidden），禁止访问 uBus 接口。"),
        causes: [
          tr("uhttpd 配置禁止了跨网段/外网访问 /ubus，或防火墙策略拦截"),
          tr("反向代理未正确放行 POST /ubus 请求"),
        ],
        suggestions: [
          tr("确认手机与路由器处于同一局域网，或检查 uhttpd 的 /ubus 放行配置"),
          tr("避免通过拦截 POST /ubus 的代理地址访问"),
        ],
      ),
      404 => ErrorCodeHint(
        code: 404,
        codeLabel: 'HTTP 404',
        category: ErrorCodeCategory.http,
        title: tr("未找到 /ubus 接口路径"),
        summary: tr("路由器返回 HTTP 404（Not Found），目标地址上不存在 /ubus 入口。"),
        causes: [
          tr("路由器地址或端口号填写错误（连接到了非 OpenWrt 设备或错误端口）"),
          tr("OpenWrt 固件未安装或未启用 uhttpd-mod-ubus 模块"),
        ],
        suggestions: [
          tr("核对路由器 IP / 端口与协议（HTTP / HTTPS）是否正确"),
          tr("确认路由器已安装 uhttpd-mod-ubus 并重启 uhttpd 服务"),
        ],
      ),
      500 => ErrorCodeHint(
        code: 500,
        codeLabel: 'HTTP 500',
        category: ErrorCodeCategory.http,
        title: tr("路由器 Web 服务内部错误"),
        summary: tr("路由器 Web 服务（uhttpd / nginx）在处理请求时发生 500 内部错误。"),
        causes: [
          tr("路由器存储空间已满、内存不足或 Web 服务组件异常"),
          tr("uhttpd 与 rpcd 通信异常"),
        ],
        suggestions: [
          tr("稍后重试，或通过 SSH 重启 uhttpd 与 rpcd 服务"),
          tr("检查路由器剩余磁盘与内存空间"),
        ],
      ),
      502 || 503 || 504 => ErrorCodeHint(
        code: code,
        codeLabel: 'HTTP $code',
        category: ErrorCodeCategory.http,
        title: tr("路由器服务暂不可用"),
        summary: tr("服务器返回 HTTP {0}，路由器后端服务可能正在重启或响应超时。", [code]),
        causes: [
          tr("路由器正在重启网络、uhttpd 或 rpcd 服务"),
          tr("反向代理无法连接到后端 OpenWrt 路由器或等待响应超时"),
        ],
        suggestions: [
          tr("等待 10–30 秒待路由器服务恢复后重试"),
          tr("若使用远程反代访问，请检查隧道/反代到路由器的连通性"),
        ],
      ),
      _ => ErrorCodeHint(
        code: code,
        codeLabel: 'HTTP $code',
        category: ErrorCodeCategory.http,
        title: tr("路由器 HTTP 响应异常"),
        summary: tr("连接路由器 /ubus 接口时收到异常 HTTP 状态码 {0}。", [code]),
        causes: [
          tr("路由器 Web 服务配置异常或连接地址不正确"),
          tr("中间网络代理或防火墙拦截了请求"),
        ],
        suggestions: [
          tr("确认路由器地址、协议与端口正确，并确保处于同一局域网"),
          tr("检查路由器 uhttpd / nginx 服务运行状态后重试"),
        ],
      ),
    };
  }
}

bool _errorCodeDialogOpen = false;
String? _lastAutoErrorSignature;
DateTime? _lastAutoErrorAt;

@visibleForTesting
void resetErrorCodeDialogState() {
  _errorCodeDialogOpen = false;
  _lastAutoErrorSignature = null;
  _lastAutoErrorAt = null;
}

/// Automatically shows the error-code diagnostic dialog when [message] (or
/// [code]) contains a recognized error code. Deduplicates back-to-back calls
/// and never stacks multiple dialogs.
void maybeShowErrorCodeDialog(
  BuildContext context, {
  required String message,
  int? code,
  String? title,
}) {
  final hint = ErrorCodeHint.resolve(message, explicitCode: code);
  if (hint == null) return;
  if (_errorCodeDialogOpen) return;

  final now = DateTime.now();
  final sig = '${hint.codeLabel}|${message.trim()}';
  if (_lastAutoErrorSignature == sig &&
      _lastAutoErrorAt != null &&
      now.difference(_lastAutoErrorAt!) < const Duration(seconds: 2)) {
    return;
  }
  _lastAutoErrorSignature = sig;
  _lastAutoErrorAt = now;

  void open() {
    if (!context.mounted || _errorCodeDialogOpen) return;
    if (Navigator.maybeOf(context) == null) return;
    unawaited(
      showErrorCodeDialog(
        context,
        message: message,
        code: code,
        title: title,
      ),
    );
  }

  final phase = SchedulerBinding.instance.schedulerPhase;
  if (phase == SchedulerPhase.persistentCallbacks ||
      phase == SchedulerPhase.transientCallbacks ||
      phase == SchedulerPhase.midFrameMicrotasks) {
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
  } else {
    open();
  }
}

/// Explicitly opens the native Prism UI error-code diagnostic dialog.
Future<void> showErrorCodeDialog(
  BuildContext context, {
  required String message,
  int? code,
  String? title,
}) async {
  if (!context.mounted || _errorCodeDialogOpen) return;
  if (Navigator.maybeOf(context) == null) return;
  final hint = ErrorCodeHint.resolve(message, explicitCode: code);
  if (hint == null) return;

  AppLogger.instance.warn(
    'ErrorDialog',
    tr("弹出错误提示 [{0}] {1} | {2}", [hint.codeLabel, hint.title, message.trim()]),
  );
  _errorCodeDialogOpen = true;
  try {
    if (IOSControl.enabled) {
      final details = [
        hint.summary,
        if (message.trim().isNotEmpty) tr("原始报错：{0}", [message.trim()]),
        if (hint.causes.isNotEmpty) [tr("常见原因"), ...hint.causes].join('\n'),
        if (hint.suggestions.isNotEmpty)
          [tr("排查建议"), ...hint.suggestions].join('\n'),
      ].join('\n\n');
      final copy = await showConfirmDialog(
        context,
        title: '[${hint.codeLabel}] ${title ?? hint.title}',
        message: details,
        cancelLabel: tr("我知道了"),
        confirmLabel: tr("复制报错"),
      );
      if (copy) {
        await Clipboard.setData(
          ClipboardData(text: '[${hint.codeLabel}] ${hint.title}\n$details'),
        );
        if (context.mounted) {
          ui.BannerHost.maybeOf(context)
              ?.show(tr("已复制报错详情"), level: ui.BannerLevel.success);
        }
      }
      return;
    }
    await ui.showFloatingDialog<void>(
      context: context,
      child: _ErrorCodeHintDialog(
        hint: hint,
        rawMessage: message.trim(),
        titleOverride: title,
      ),
    );
  } finally {
    _errorCodeDialogOpen = false;
  }
}

class _ErrorCodeHintDialog extends StatelessWidget {
  const _ErrorCodeHintDialog({
    required this.hint,
    required this.rawMessage,
    this.titleOverride,
  });

  final ErrorCodeHint hint;
  final String rawMessage;
  final String? titleOverride;

  Future<void> _copyDetails(BuildContext context) async {
    final text = StringBuffer()
      ..writeln('[${hint.codeLabel}] ${hint.title}')
      ..writeln(tr("原始报错：{0}", [rawMessage]))
      ..writeln(tr("说明：{0}", [hint.summary]));
    await Clipboard.setData(ClipboardData(text: text.toString().trim()));
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ui.BannerHost.maybeOf(
      context,
    )?.show(tr("已复制报错详情"), level: ui.BannerLevel.success);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.AlertDialog(
      title: titleOverride ?? hint.title,
      trailing: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: StatusPill(
          label: hint.codeLabel,
          tone: StatusTone.error,
          compact: true,
        ),
      ),
      actions: [
        ui.TextButton(
          onPressed: () => _copyDetails(context),
          child: Text(tr("复制报错")),
        ),
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("我知道了")),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            hint.summary,
            style: ui.AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurface),
          ),
          if (rawMessage.isNotEmpty)
            DashboardBlock(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              radius: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    tr("原始报错"),
                    style: ui.AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  Text(
                    rawMessage,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.destructive),
                  ),
                ],
              ),
            ),
          if (hint.causes.isNotEmpty)
            _HintBulletSection(
              heading: tr("常见原因"),
              items: hint.causes,
              numbered: false,
            ),
          if (hint.suggestions.isNotEmpty)
            _HintBulletSection(
              heading: tr("排查建议"),
              items: hint.suggestions,
              numbered: true,
            ),
        ],
      ),
    );
  }
}

class _HintBulletSection extends StatelessWidget {
  const _HintBulletSection({
    required this.heading,
    required this.items,
    required this.numbered,
  });

  final String heading;
  final List<String> items;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          heading,
          style: ui.AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: cs.onSurface),
        ),
        for (var i = 0; i < items.length; i++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                numbered ? '${i + 1}.' : '•',
                style: ui.AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: cs.primary),
              ),
              Expanded(
                child: Text(
                  items[i],
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

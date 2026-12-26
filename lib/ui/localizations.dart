import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:maofan_router/ui/language.dart';

class MaofanLocalizations extends UiLocalizations {
  @override
  String get back => tr("返回");
  @override
  String get cancel => tr("取消");
  @override
  String get clearSearch => tr("清空搜索");
  @override
  String get close => tr("关闭");
  @override
  String get copy => tr("复制");
  @override
  String get cut => tr("剪切");
  @override
  String get dialog => tr("对话框");
  @override
  String get hidePassword => tr("隐藏密码");
  @override
  String get more => tr("更多");
  @override
  String get noSearchResults => tr("无搜索结果");
  @override
  String get paste => tr("粘贴");
  @override
  String get reset => tr("重置");
  @override
  String get select => tr("选择");
  @override
  String get search => tr("搜索");
  @override
  String get selectAll => tr("全选");
  @override
  String get showLess => tr("收起");
  @override
  String get showMore => tr("展开");
  @override
  String get showPassword => tr("显示密码");
  @override
  String get sort => tr("排序");
  @override
  String get submit => tr("提交");
}

class MaofanLocalizationsDelegate
    extends LocalizationsDelegate<UiLocalizations> {
  const MaofanLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture(MaofanLocalizations());

  @override
  bool shouldReload(MaofanLocalizationsDelegate old) => false;
}

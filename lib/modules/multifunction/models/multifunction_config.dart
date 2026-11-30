import 'package:flutter/material.dart';
import 'package:moviepilot_mobile/modules/multifunction/models/multifunction_models.dart';

const utilityItems = [
  MultifunctionItem(
    title: '媒体整理',
    subtitle: '命名、归档与去重',
    route: '/media-organize',
    icon: Icons.folder_outlined,
    accent: Color(0xFF8E44AD),
  ),
  MultifunctionItem(
    title: '文件管理',
    subtitle: '浏览和管理存储文件',
    route: '/file-manager',
    icon: Icons.snippet_folder_outlined,
    accent: Color(0xFF6D5DF6),
  ),
  MultifunctionItem(
    title: '用户管理',
    subtitle: '账号、角色与权限管理',
    route: '/user-management',
    icon: Icons.people_outline,
    accent: Color(0xFF00B894),
  ),
  MultifunctionItem(
    title: '工作流',
    subtitle: '管理自动化流程',
    route: '/workflow',
    icon: Icons.account_tree_outlined,
    accent: Color(0xFF0AA8A8),
  ),
];

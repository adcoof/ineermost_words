/// 用户资料：昵称与头像，用于群聊中的真人标识。
library;

import '../data/app_settings_repository.dart' show kDefaultUserName;

class UserProfile {
  /// 自定义昵称；空串表示未设置。
  final String nickname;

  /// 头像文件绝对路径；null=未设置。
  final String? avatarPath;

  const UserProfile({this.nickname = '', this.avatarPath});

  static const empty = UserProfile();

  /// 群聊/UI 显示名：昵称优先，留空回退「用户」。
  String get displayName {
    final n = nickname.trim();
    return n.isEmpty ? kDefaultUserName : n;
  }

  bool get hasAvatar => avatarPath != null && avatarPath!.isNotEmpty;
}

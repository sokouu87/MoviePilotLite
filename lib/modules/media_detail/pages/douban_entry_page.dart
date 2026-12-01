import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:moviepilot_mobile/modules/media_detail/models/douban_comment_models.dart';
import 'package:moviepilot_mobile/utils/douban_web_rules.dart';
import 'package:moviepilot_mobile/utils/open_url.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';
import 'package:moviepilot_mobile/utils/web_view_screen.dart';

double doubanFontSize(BuildContext context, double phoneSize) =>
    MediaQuery.sizeOf(context).shortestSide >= 520 ? phoneSize + 3 : phoneSize;

class DoubanEntryPage {
  const DoubanEntryPage.comment(DoubanComment this.comment, {this.subjectId})
    : review = null;
  const DoubanEntryPage.review(DoubanReview this.review, {this.subjectId})
    : comment = null;

  final DoubanComment? comment;
  final DoubanReview? review;
  final String? subjectId;

  static final _numericId = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _subjectPage = RegExp(
    r'^/(?:movie/|tv/)?subject/([1-9][0-9]*)(?:/comments|/reviews)?/?$',
  );
  static final _desktopReview = RegExp(r'^/review/[1-9][0-9]*/?$');

  Uri? get destination {
    final uri = Uri.tryParse(review?.url?.trim() ?? comment?.url?.trim() ?? '');
    String? subject = subjectId;
    if (uri != null &&
        isDoubanWebUri(uri) &&
        doubanReadingHosts.contains(uri.host)) {
      if (uri.host == 'movie.douban.com' && _desktopReview.hasMatch(uri.path)) {
        return uri.replace(host: 'm.douban.com', path: '/movie${uri.path}');
      }
      final generic = _subjectPage.firstMatch(uri.path);
      if (generic == null ||
          uri.queryParameters.containsKey('comment_id') ||
          uri.hasFragment) {
        return uri;
      }
      subject ??= generic.group(1);
    }
    final reviewId = review?.id;
    if (reviewId != null && _numericId.hasMatch(reviewId)) {
      return Uri.https('m.douban.com', '/movie/review/$reviewId/');
    }
    if (subject == null || !_numericId.hasMatch(subject)) return null;
    final section = review == null ? 'comments' : 'reviews';
    return Uri.https('m.douban.com', '/movie/subject/$subject/$section');
  }

  void open(BuildContext context) {
    final url = destination;
    if (url == null) {
      ToastUtil.info('暂无可打开的豆瓣评论链接');
      return;
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WebViewScreen.douban(url: url.toString()),
        ),
      );
    } else {
      WebUtil.open(url: url.toString(), internal: false);
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:moviepilot_mobile/modules/media_detail/models/douban_comment_models.dart';
import 'package:moviepilot_mobile/utils/open_url.dart';
import 'package:moviepilot_mobile/utils/web_view_screen.dart';

double doubanFontSize(BuildContext context, double phoneSize) =>
    MediaQuery.sizeOf(context).shortestSide >= 520 ? phoneSize + 3 : phoneSize;

class DoubanEntryPage extends StatelessWidget {
  const DoubanEntryPage.comment(
    DoubanComment this.comment, {
    super.key,
    this.subjectId,
  }) : review = null;
  const DoubanEntryPage.review(DoubanReview this.review, {super.key})
    : comment = null,
      subjectId = null;

  final DoubanComment? comment;
  final DoubanReview? review;
  final String? subjectId;

  static final _numericId = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _subjectPage = RegExp(
    r'^/(?:movie/|tv/)?subject/[1-9][0-9]*(?:/comments)?/?$',
  );

  Uri? get _originalUrl {
    final uri = Uri.tryParse(review?.url ?? comment?.url ?? '');
    if (uri != null &&
        isDoubanWebUri(uri) &&
        const {
          'movie.douban.com',
          'm.douban.com',
          'www.douban.com',
          'douban.com',
        }.contains(uri.host)) {
      final isGenericSubjectLink =
          comment != null &&
          _subjectPage.hasMatch(uri.path) &&
          !uri.queryParameters.containsKey('comment_id') &&
          !uri.hasFragment;
      if (!isGenericSubjectLink) return uri;
    }
    final id = review?.id;
    if (id != null && _numericId.hasMatch(id)) {
      return Uri.https('movie.douban.com', '/review/$id/');
    }
    return null;
  }

  void _openWeb(BuildContext context, Uri url) {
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

  void open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => this));
  }

  @override
  Widget build(BuildContext context) {
    final isReview = review != null;
    final author = review?.author ?? comment?.author;
    final content = (review?.abstract ?? comment?.comment ?? '').trim();
    final url = _originalUrl;
    final id = subjectId;
    final listUrl = comment != null && id != null && _numericId.hasMatch(id)
        ? Uri.https('movie.douban.com', '/subject/$id/comments')
        : null;
    final destination = url ?? listUrl;
    final count = review?.commentsCount;
    return Scaffold(
      appBar: AppBar(title: Text(isReview ? '豆瓣影评' : '豆瓣短评')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (review?.title?.isNotEmpty == true)
              Text(
                review!.title!,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            const SizedBox(height: 8),
            Text(
              [
                author?.name ?? '豆瓣用户',
                review?.createTime ?? comment?.createTime,
              ].whereType<String>().join('　'),
            ),
            const SizedBox(height: 20),
            if (isReview) const Text('影评摘要'),
            SelectableText(
              content.isEmpty ? '豆瓣未提供内容' : content,
              style: TextStyle(
                fontSize: doubanFontSize(context, 16),
                height: 1.6,
              ),
            ),
            const Divider(height: 36),
            if (count != null) Text('$count 条回应'),
            Text(
              isReview
                  ? url == null
                        ? 'MoviePilot 仅提供影评摘要，这条影评暂无可打开的原文链接。'
                        : '在豆瓣可查看全文及回应。'
                  : url == null
                  ? '这条短评暂无原文链接。'
                  : '回应以豆瓣页面为准。',
            ),
            if (destination != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _openWeb(context, destination),
                  child: Text(url == null ? '打开豆瓣短评列表' : '在豆瓣打开原文'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

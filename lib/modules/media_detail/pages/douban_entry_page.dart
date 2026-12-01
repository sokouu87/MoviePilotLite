import 'package:flutter/material.dart';
import 'package:moviepilot_mobile/modules/media_detail/models/douban_comment_models.dart';
import 'package:moviepilot_mobile/utils/open_url.dart';

double doubanFontSize(BuildContext context, double phoneSize) =>
    MediaQuery.sizeOf(context).shortestSide >= 520 ? phoneSize + 3 : phoneSize;

class DoubanEntryPage extends StatelessWidget {
  const DoubanEntryPage.comment(DoubanComment this.comment, {super.key})
    : review = null;
  const DoubanEntryPage.review(DoubanReview this.review, {super.key})
    : comment = null;

  final DoubanComment? comment;
  final DoubanReview? review;

  void open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => this));
  }

  @override
  Widget build(BuildContext context) {
    final isReview = review != null;
    final author = review?.author ?? comment?.author;
    final content = (review?.abstract ?? comment?.comment ?? '').trim();
    final url = Uri.tryParse(review?.url ?? comment?.url ?? '');
    final canOpen =
        url != null &&
        url.scheme == 'https' &&
        (url.host == 'douban.com' || url.host.endsWith('.douban.com'));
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
                  ? 'MoviePilot 仅提供影评摘要。全文及回应可前往豆瓣查看。'
                  : 'MoviePilot 未提供这条短评的回应数据。',
            ),
            if (canOpen)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => WebUtil.open(url: url.toString()),
                  child: const Text('在豆瓣打开'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

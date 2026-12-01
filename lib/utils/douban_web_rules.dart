bool isDoubanWebUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    (uri.host == 'douban.com' || uri.host.endsWith('.douban.com'));

const doubanReadingHosts = {
  'movie.douban.com',
  'm.douban.com',
  'www.douban.com',
  'douban.com',
};

final _readingPath = RegExp(
  r'^/(?:(?:movie|tv)/)?(?:subject|review)/[1-9][0-9]*(?:/|$)',
);
final _adResources = doubanAdResourceFilters.map(RegExp.new).toList();

bool isDoubanReadingPage(Uri uri) =>
    isDoubanWebUri(uri) &&
    doubanReadingHosts.contains(uri.host) &&
    _readingPath.hasMatch(uri.path);

bool isDoubanAdNavigation(Uri uri) =>
    _adResources.any((pattern) => pattern.hasMatch(uri.toString())) ||
    (isDoubanWebUri(uri) && uri.path.startsWith('/doubanapp/'));

const doubanReadingScript = r'''
(() => {
  if (location.protocol !== 'https:' ||
      !['movie.douban.com', 'm.douban.com', 'www.douban.com', 'douban.com'].includes(location.hostname) ||
      !/^\/(?:(?:movie|tv)\/)?(?:subject|review)\/[1-9][0-9]*(?:\/|$)/.test(location.pathname)) return;
  function hidePromotions() {
    const root = document.head || document.documentElement;
    if (!root || document.getElementById('mplite-douban-reading')) return;
    const style = document.createElement('style');
    style.id = 'mplite-douban-reading';
    style.textContent = [
      '[id^="dale_"]', '[data-ad-unit]', '[data-douban-ad]',
      '.advertisement', '.channel_promo', '.open-app-banner',
      '.app-download-banner', '.download-app-banner', '.app-promo-banner',
      '.nav-open-app', '.open-in-app-fixed-bottom', '.promo_top_banner',
      '.download-app', 'a[href^="https://www.douban.com/doubanapp/"]',
      'iframe[src*="/view/dale-online/"]', 'iframe[src*="erebor.douban.com/"]',
      'iframe[src*="//googleads.g.doubleclick.net/"]',
      'iframe[src*="//pos.baidu.com/"]', 'iframe[src*="//at3.doubanio.com/"]',
      'iframe[src*="//at4.doubanio.com/"]'
    ].join(',') + '{display:none !important} ' +
      'body > div:has(> img[alt="弹窗关闭图标"]) {display:none !important} ' +
      '.rec_topics:has(> a[href^="https://erebor.douban.com/"]) {display:none !important}';
    root.appendChild(style);
  }
  hidePromotions();
  if (!document.documentElement) {
    document.addEventListener('DOMContentLoaded', hidePromotions, {once:true});
  }
})();
''';

const doubanAdResourceFilters = [
  r'^https?://erebor\.douban\.com/',
  r'^https?://at[0-9]+\.doubanio\.com/',
  r'^https?://(pos\.baidu\.com|cpro\.baidustatic\.com|eclick\.baidu\.com)/',
  r'^https?://([^/]+\.)?douban\.com/view/dale-online/',
  r'^https?://([^/]+\.)?doubanio\.com/.*[/]js/ad\.',
];

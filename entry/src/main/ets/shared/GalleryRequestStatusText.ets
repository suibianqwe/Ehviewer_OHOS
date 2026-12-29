export function galleryRequestStatusZh(text: string): string {
  if (text.startsWith('IP temporarily banned: ')) {
    const remaining = text.substring('IP temporarily banned: '.length)
      .replace(/ days?/g, ' 天').replace(/ hours?/g, ' 小时')
      .replace(/ minutes?/g, ' 分钟').replace(/ seconds?/g, ' 秒').replace(/, /g, ' ');
    return '当前出口 IP 被站点临时封禁，预计 ' + remaining + '后解除';
  }
  if (text.startsWith('Temporary network error: HTTP ')) {
    return '站点暂时无法响应（' + text.substring('Temporary network error: '.length) + '），请稍后重试';
  }
  if (/^HTTP \d+$/.test(text)) {
    return '站点返回错误（' + text + '）';
  }
  switch (text) {
    case 'No watched tags': return '账号还没有订阅标签';
    case 'IP temporarily banned': return '当前出口 IP 被站点临时封禁，请稍后重试';
    case 'IP banned': return '当前出口 IP 被站点封禁';
    case 'Server asked to wait before retrying':
    case 'Too many requests: slow down and retry later': return '请求过于频繁，请稍后重试';
    case 'Access denied: captcha is required':
    case 'Site verification required; use web sign in':
    case 'Site protection is blocking the request; retry after web verification': return '站点要求验证，请在网页中完成验证后重试';
    case 'Login or Cookie required': return '站点需要登录，请重新登录并检查账号的站点访问权限';
    case 'Access denied: check login cookies or site permission': return '站点拒绝访问，请检查登录状态和站点权限';
    case 'Proxy authentication required': return '代理要求身份验证，请检查代理账号和密码';
    case 'Not found: the gallery or page may have been removed': return '请求的画廊或页面不存在，可能已被移除';
    case 'Image limit reached: wait for quota reset or use original site settings': return '已达到图片额度，请等待额度恢复';
    case 'Content warning page returned; retry after Cookie refresh': return '站点返回了内容警告，请在网页中确认后重试';
    case 'The server returned an empty response': return '站点返回了空响应，请稍后重试';
    case 'Response is not HTML; check content encoding or network interception': return '站点返回了非网页内容，请检查网络或代理设置';
    case 'No gallery rows parsed': return '无法从站点页面读取画廊列表，页面格式可能已变更';
    case 'No top-list rows parsed': return '无法从站点页面读取排行榜';
    case 'Gallery unavailable':
    case 'Gallery is unavailable': return '站点提示此画廊当前不可访问';
    case 'Gallery removed': return '站点提示此画廊已被移除';
    case 'No gallery identity parsed':
    case 'Invalid gallery gid': return '无法从站点页面读取画廊详情，页面格式可能已变更';
    case 'Unable to read comments from the gallery page': return '站点返回了评论，但应用无法读取，请刷新详情后重试';
    case 'Comments unavailable': return '评论暂时无法加载';
    case 'Previews unavailable': return '预览暂时无法加载';
    case 'Tags unavailable': return '标签暂时无法加载';
    case 'Comments hidden by the local blacklist': return '评论已被本地黑名单隐藏';
    case 'Unable to read the comment vote response': return '无法确认评论投票是否成功';
    case 'Unable to read the tag vote response': return '无法确认标签投票是否成功';
    case 'No image URL parsed':
    case 'No image URL parsed from showpage API': return '无法从站点响应读取本页图片地址';
    case 'Image download failed': return '图片下载失败';
    case 'Gallery request failed':
    case 'Network request failed': return '网络请求失败，请检查网络后重试';
    case 'Network timeout: please retry or adjust proxy/DNS settings': return '网络请求超时，请重试或检查代理和 DNS 设置';
    case 'DNS lookup failed: check network, built-in hosts or DoH settings': return '无法解析站点域名，请检查网络、内置 hosts 或 DoH 设置';
    case 'TLS connection failed: check network interception or domain fronting settings': return '无法建立安全连接，请检查网络和域名前置设置';
    case 'Connection refused: check proxy settings': return '连接被拒绝，请检查网络和代理设置';
    case 'Unable to connect to the site': return '无法连接到站点，请检查网络后重试';
    case 'Too many redirects: check sign-in or proxy settings': return '站点重定向次数过多，请检查登录状态和代理设置';
    case 'The server returned the same page again': return '站点重复返回了同一页，请稍后重试';
    default: return '';
  }
}

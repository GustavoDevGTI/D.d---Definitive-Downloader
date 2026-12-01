"""Find photos and videos on a requested page and download only the chosen one.

Videos come from the extractor (yt-dlp), which knows the platforms and the
<video> tags of generic pages. Photos and direct video files come from the
page HTML, read with a size limit and without running scripts.
"""
from html.parser import HTMLParser
import hashlib
import ipaddress
import json
from pathlib import Path
import re
import socket
import subprocess
from urllib.parse import urljoin, urlparse, urldefrag

import requests
from yt_dlp import YoutubeDL
from common import MusicError, clean_text, emit
import capture_audio
from capture_audio import login_platform, needs_login, page_url, session_cookies, use_session
from runtime_paths import extractor_options
from transfer_progress import TransferProgress

MAX_ITEMS = 120
MAX_PAGE_BYTES = 5 * 1024 * 1024
MAX_IMAGE_BYTES = 50 * 1024 * 1024
MAX_VIDEO_BYTES = 2 * 1024 * 1024 * 1024
MAX_URL = 1500
# The whole answer must fit in one protocol line (32 KiB) with room to spare.
RESULT_BYTES = 28000
IMAGE_EXTENSIONS = ('jpg', 'jpeg', 'jfif', 'png', 'gif', 'webp', 'avif', 'bmp')
VIDEO_EXTENSIONS = ('mp4', 'm4v', 'mov', 'webm', 'mkv')
SKIP_NAMES = ('favicon', 'sprite', 'spacer', 'pixel', 'blank.gif', 'transparent.gif',
              '1x1', 'tracking', 'beacon')
NO_MEDIA = 'Nenhuma foto ou vídeo foi encontrado nesta página.'
# Resolution steps (16:9 equivalent height). 8K only names sources; the
# limits offered to reduce a file go from 4K to 144p.
TIERS = (4320, 2160, 1440, 1080, 720, 480, 360, 240, 144)
LIMITS = (2160, 1440, 1080, 720, 480, 360, 240, 144)
MAX_QUALITIES = 9
TRANSCODE_SECONDS = 3000


def equivalent(width, height):
    """16:9 equivalent height: 1920x800 and 1080x1920 both count as 1080."""
    width, height = int(width or 0), int(height or 0)
    if width <= 0 or height <= 0:
        return max(width, height, 0)
    return max(min(width, height), round(max(width, height) * 9 / 16))


def tier(value):
    for step in TIERS:
        if value >= step * 0.92:
            return step
    return int(value)


def max_height(request):
    value = request.get('maxHeight', 0)
    if type(value) is not int or not (value == 0 or value in LIMITS):
        raise MusicError('Resolução inválida.')
    return value


def _headers(referer=None):
    try:
        from yt_dlp.utils.networking import std_headers
        agent = std_headers.get('User-Agent')
    except Exception:
        agent = None
    headers = {'User-Agent': agent or 'Mozilla/5.0',
               'Accept-Language': 'pt-BR,pt;q=0.9,en;q=0.8'}
    if referer:
        headers['Referer'] = referer
    return headers


def _private(host):
    """True when the name resolves to this machine or a private network."""
    try:
        addresses = {info[4][0] for info in socket.getaddrinfo(host, None)}
    except OSError:
        raise MusicError('Não foi possível encontrar o servidor da mídia.') from None
    for address in addresses:
        ip = ipaddress.ip_address(address.split('%')[0])
        if (ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved
                or ip.is_multicast or ip.is_unspecified):
            return True
    return False


def _checked(url, page_host):
    """Media found on a page may reach the internal network only on the page's own host."""
    url = page_url(url)
    host = (urlparse(url).hostname or '').lower()
    if host != page_host and _private(host):
        raise MusicError('A mídia aponta para um endereço interno e foi recusada.')
    return url


def _get(session, url, page_host, maximum, referer=None, accept=None):
    """Bounded GET following at most five redirects, each one checked again."""
    for _ in range(6):
        url = _checked(url, page_host)
        response = session.get(url, headers=_headers(referer), timeout=(10, 30),
                               stream=True, allow_redirects=False)
        if response.is_redirect:
            location = response.headers.get('Location', '')
            response.close()
            url = urljoin(url, location)
            continue
        if response.status_code != 200:
            response.close()
            raise MusicError(f'O servidor respondeu HTTP {response.status_code}.')
        length = response.headers.get('Content-Length')
        if length and length.isdigit() and int(length) > maximum:
            response.close()
            raise MusicError('A mídia ultrapassa o limite de tamanho.')
        kind = (response.headers.get('Content-Type') or '').split(';')[0].strip().lower()
        if accept and not accept(kind):
            response.close()
            raise MusicError('O endereço não entregou o tipo de conteúdo esperado.')
        return response, url, kind
    raise MusicError('Muitos redirecionamentos.')


class PageMedia(HTMLParser):
    """Collects photo and video addresses without running the page."""

    def __init__(self, base):
        super().__init__(convert_charrefs=True)
        self.base = base
        self.title = ''
        self.meta_title = ''
        self.found = []  # (kind, url, title, width, height)
        self._in_title = False

    def _add(self, kind, value, title='', width=0, height=0):
        if not isinstance(value, str):
            return
        value = value.strip()
        if not value or value.startswith(('data:', 'blob:', 'javascript:')):
            return
        url = urldefrag(urljoin(self.base, value))[0]
        if urlparse(url).scheme not in ('http', 'https') or len(url) > MAX_URL:
            return
        self.found.append((kind, url, title, width, height))

    @staticmethod
    def _size(value):
        try:
            return int(str(value).strip().rstrip('px'))
        except (TypeError, ValueError):
            return 0

    @staticmethod
    def _largest(srcset):
        best, best_size = None, -1.0
        for part in (srcset or '').split(','):
            pieces = part.strip().split()
            if not pieces:
                continue
            size = 1.0
            if len(pieces) > 1:
                try:
                    size = float(pieces[1][:-1])
                except ValueError:
                    size = 1.0
            if size > best_size:
                best, best_size = pieces[0], size
        return best

    def handle_starttag(self, tag, attrs):
        a = {key.lower(): value for key, value in attrs if value is not None}
        if tag == 'base' and a.get('href') and self.base:
            self.base = urljoin(self.base, a['href'])
        elif tag == 'title':
            self._in_title = True
        elif tag == 'meta':
            name = (a.get('property') or a.get('name') or '').lower()
            content = a.get('content')
            if name in ('og:image', 'og:image:url', 'og:image:secure_url', 'twitter:image',
                        'twitter:image:src'):
                self._add('image', content)
            elif name in ('og:video', 'og:video:url', 'og:video:secure_url',
                          'twitter:player:stream'):
                self._add('video', content)
            elif name == 'og:title' and content:
                self.meta_title = content
        elif tag == 'link' and (a.get('rel') or '').lower() == 'image_src':
            self._add('image', a.get('href'))
        elif tag == 'img':
            width, height = self._size(a.get('width')), self._size(a.get('height'))
            source = (self._largest(a.get('srcset') or a.get('data-srcset'))
                      or a.get('data-src') or a.get('data-original') or a.get('src'))
            self._add('image', source, a.get('alt') or a.get('title') or '', width, height)
        elif tag == 'source':
            kind = (a.get('type') or '').lower()
            if kind.startswith('video/'):
                self._add('video', a.get('src'))
            elif a.get('srcset'):
                self._add('image', self._largest(a.get('srcset')))
        elif tag == 'video':
            self._add('video', a.get('src'))
            self._add('image', a.get('poster'))
        elif tag == 'a':
            href = a.get('href') or ''
            extension = _extension(href)
            if extension in IMAGE_EXTENSIONS:
                self._add('image', href, a.get('title') or '')
            elif extension in VIDEO_EXTENSIONS:
                self._add('video', href, a.get('title') or '')

    def handle_endtag(self, tag):
        if tag == 'title':
            self._in_title = False

    def handle_data(self, data):
        if self._in_title and len(self.title) < 300:
            self.title += data


def _extension(url):
    path = urlparse(url).path.lower()
    name = path.rsplit('/', 1)[-1]
    return name.rsplit('.', 1)[-1] if '.' in name else ''


def _name_from(url, fallback):
    name = urlparse(url).path.rsplit('/', 1)[-1]
    name = re.sub(r'\.[A-Za-z0-9]{2,5}$', '', name)
    name = clean_text(re.sub(r'[_+-]+', ' ', requests.utils.unquote(name)))
    return name[:160] if len(name) >= 3 and not re.fullmatch(r'[0-9a-f ]{16,}', name) else fallback


def _skipped(url, width, height):
    lower = url.lower()
    if any(word in lower for word in SKIP_NAMES):
        return True
    extension = _extension(url)
    if extension in ('svg', 'ico'):
        return True
    return bool(width and height and (width < 64 or height < 64))


def _identity(kind, url, extra=''):
    return hashlib.sha256(f'{kind}\0{url}\0{extra}'.encode()).hexdigest()


def _page_html(session, url, page_host):
    try:
        response, final, kind = _get(session, url, page_host, MAX_PAGE_BYTES)
    except MusicError:
        return None, url, ''
    with response:
        if kind.startswith('image/') or kind.startswith('video/'):
            # The address is the media itself.
            return None, final, kind
        if kind not in ('text/html', 'application/xhtml+xml', ''):
            return None, final, kind
        data = bytearray()
        for block in response.iter_content(65536):
            data.extend(block)
            if len(data) > MAX_PAGE_BYTES:
                break
        encoding = response.encoding or 'utf-8'
    try:
        return bytes(data).decode(encoding, errors='replace'), final, kind
    except LookupError:
        return bytes(data).decode('utf-8', errors='replace'), final, kind


def _videos(url, cookies, platform):
    """Videos known to the extractor; an unsupported page simply has none."""
    found, title = [], ''
    options = capture_audio.options()
    options['format'] = 'bv*+ba/b'
    try:
        with YoutubeDL(options) as extractor:
            use_session(extractor, cookies)
            info = extractor.extract_info(url, download=False)
    except Exception as error:
        if needs_login(platform, error):
            return None, ''
        return [], ''
    title = clean_text((info or {}).get('title') or '')
    for item in capture_audio.entries(info):
        if item.get('is_live') or item.get('live_status') in ('is_live', 'is_upcoming'):
            continue
        if item.get('has_drm'):
            continue
        reference = item.get('webpage_url') or item.get('original_url') or url
        try:
            reference = page_url(reference)
        except MusicError:
            continue
        duration = item.get('duration')
        milliseconds = round(duration * 1000) if isinstance(duration, (int, float)) else 0
        if not 0 <= milliseconds <= capture_audio.MAX_DURATION:
            continue
        identity = str(item.get('id') or reference)
        width, height = int(item.get('width') or 0), int(item.get('height') or 0)
        qualities = _qualities(item.get('formats'), milliseconds / 1000)
        thumbnail = item.get('thumbnail') if isinstance(item.get('thumbnail'), str) else ''
        found.append({
            'id': _identity('video', reference, identity), 'kind': 'video', 'via': 'extractor',
            'url': reference, 'entry': identity[:200],
            'title': clean_text(item.get('title') or item.get('id') or 'Vídeo')[:200],
            'thumb': thumbnail if thumbnail.startswith('https://') and len(thumbnail) <= MAX_URL else '',
            'w': width, 'h': height,
            'ms': milliseconds, 'ext': 'mp4',
            **({'q': qualities} if qualities else {}),
        })
    return found, title


def _size(entry, seconds):
    for key in ('filesize', 'filesize_approx'):
        value = entry.get(key)
        if isinstance(value, (int, float)) and value > 0:
            return int(value)
    rate = entry.get('tbr')
    if isinstance(rate, (int, float)) and rate > 0 and seconds:
        return int(rate * 125 * seconds)
    return 0


def _qualities(formats, seconds=0):
    """[[tier, estimated bytes or 0], ...] from the formats the platform offers."""
    if not isinstance(formats, list):
        return []
    audio, best = 0, {}
    for entry in formats:
        if not isinstance(entry, dict):
            continue
        has_video = entry.get('vcodec') not in (None, 'none')
        has_audio = entry.get('acodec') not in (None, 'none')
        if not has_video and has_audio:
            audio = max(audio, _size(entry, seconds))
            continue
        level = equivalent(entry.get('width'), entry.get('height'))
        if not has_video or level < 100:
            continue
        step = tier(level)
        if step not in TIERS:
            continue
        rate = entry.get('tbr') if isinstance(entry.get('tbr'), (int, float)) else 0
        size = _size(entry, seconds)
        if step not in best or rate > best[step][0]:
            best[step] = (rate, size, has_audio)
    return [[step, size + (0 if muxed or not size else audio)]
            for step, (_, size, muxed) in sorted(best.items(), reverse=True)][:MAX_QUALITIES]


def analyze(url, session=None):
    url = page_url(url)
    platform = login_platform(url)
    cookies = session_cookies(platform, session)
    page_host = (urlparse(url).hostname or '').lower()
    emit('stage', message='Procurando vídeos na página')
    videos, extractor_title = _videos(url, cookies, platform)
    if videos is None:
        return {'loginRequired': platform, 'sessionRejected': bool(cookies), 'pageUrl': url}
    emit('stage', message='Procurando fotos na página')
    with requests.Session() as http:
        for cookie in cookies:
            http.cookies.set_cookie(cookie)
        html, final, kind = _page_html(http, url, page_host)
    items, seen = list(videos), {item['url'] for item in videos if item['via'] == 'direct'}
    page_title = extractor_title
    if html is None and (kind.startswith('image/') or kind.startswith('video/')) and not videos:
        media_kind = 'image' if kind.startswith('image/') else 'video'
        items.append({'id': _identity(media_kind, final), 'kind': media_kind, 'via': 'direct',
                      'url': final, 'title': _name_from(final, 'Mídia'), 'thumb': '',
                      'w': 0, 'h': 0, 'ms': 0, 'ext': _extension(final)})
    elif html is not None:
        parser = PageMedia(final)
        try:
            parser.feed(html)
            parser.close()
        except Exception:
            pass
        page_title = page_title or clean_text(parser.meta_title or parser.title)
        known_videos = bool(videos)
        for media_kind, media, alt, width, height in parser.found:
            if media in seen or _skipped(media, width, height):
                continue
            if media_kind == 'video':
                if known_videos or _extension(media) not in VIDEO_EXTENSIONS:
                    # The extractor already resolved the page's players.
                    continue
            seen.add(media)
            fallback = 'Vídeo' if media_kind == 'video' else 'Foto'
            title = clean_text(alt)[:160] if alt and len(clean_text(alt)) >= 3 else _name_from(media, fallback)
            items.append({'id': _identity(media_kind, media), 'kind': media_kind, 'via': 'direct',
                          'url': media, 'title': title or fallback, 'thumb': '',
                          'w': width, 'h': height, 'ms': 0, 'ext': _extension(media)})
    result, truncated = [], False
    for item in items:
        if len(result) == MAX_ITEMS or len(json.dumps(result + [item]).encode()) > RESULT_BYTES:
            truncated = True
            break
        result.append(item)
    if not result:
        raise MusicError(NO_MEDIA)
    title = (page_title or urlparse(url).hostname or 'Mídias')[:160]
    return {'title': title, 'pageUrl': url, 'items': result, 'truncated': truncated}


IMAGE_SIGNATURES = (
    (b'\xff\xd8\xff', 'jpg'), (b'\x89PNG\r\n\x1a\n', 'png'), (b'GIF87a', 'gif'),
    (b'GIF89a', 'gif'), (b'BM', 'bmp'),
)


def image_type(head):
    for signature, extension in IMAGE_SIGNATURES:
        if head.startswith(signature):
            return extension
    if head[:4] == b'RIFF' and head[8:12] == b'WEBP':
        return 'webp'
    if head[4:8] == b'ftyp' and head[8:12] in (b'avif', b'avis'):
        return 'avif'
    return None


def video_type(head):
    if head[4:8] == b'ftyp':
        return 'mov' if head[8:10] == b'qt' else 'mp4'
    if head[:4] == b'\x1a\x45\xdf\xa3':
        return 'webm'
    return None


def _direct(item, directory, control, page, cookies):
    media_kind = item['kind']
    maximum = MAX_IMAGE_BYTES if media_kind == 'image' else MAX_VIDEO_BYTES
    page_host = (urlparse(page).hostname or '').lower()
    meter = TransferProgress()
    with requests.Session() as http:
        for cookie in cookies:
            http.cookies.set_cookie(cookie)
        response, _, _ = _get(http, item['url'], page_host, maximum, referer=page)
        with response:
            total = response.headers.get('Content-Length')
            total = int(total) if total and total.isdigit() else None
            staging = directory / 'media.part'
            received, head = 0, b''
            with open(staging, 'xb') as output:
                for block in response.iter_content(65536):
                    if not block:
                        continue
                    if len(head) < 32:
                        head = (head + block)[:32]
                    received += len(block)
                    if received > maximum:
                        raise MusicError('A mídia ultrapassa o limite de tamanho.')
                    if control is not None:
                        control.consume(len(block))
                    output.write(block)
                    meter.update(received, total)
            meter.update(received, total, force=True)
    detected = image_type(head) if media_kind == 'image' else video_type(head)
    if detected is None or received < 100:
        staging.unlink(missing_ok=True)
        raise MusicError('O arquivo recebido não é uma foto ou um vídeo válido.')
    path = directory / f'media.{detected}'
    staging.rename(path)
    return path


def _extracted(item, directory, control, page, cookies, platform, ffmpeg, limit=0):
    meter = TransferProgress()

    def progress(event):
        received = event.get('downloaded_bytes') or 0
        total = event.get('total_bytes')
        if received > MAX_VIDEO_BYTES or (total and total > MAX_VIDEO_BYTES):
            raise MusicError('O vídeo ultrapassa o limite de 2 GB.')
        if control is not None:
            control.consume(max(0, received - progress.received))
        progress.received = received
        meter.update(received, total or event.get('total_bytes_estimate'),
                     estimated=not total, force=event.get('status') == 'finished')

    progress.received = 0
    config = capture_audio.options(flat=False)
    config.update({
        'format': 'bv*+ba/b', 'merge_output_format': 'mp4',
        'outtmpl': str(directory / 'media.%(ext)s'),
        'progress_hooks': [progress], 'max_filesize': MAX_VIDEO_BYTES,
        'overwrites': False, 'continuedl': False, 'hls_prefer_native': True,
    })
    if limit:
        # Largest resolution up to the limit; when none fits, the smallest above
        # it, which download() then reduces to the limit.
        config['format_sort'] = [f'res:{limit}']
    if ffmpeg is not None and ffmpeg.is_file():
        config['ffmpeg_location'] = str(ffmpeg)
    with YoutubeDL(config) as extractor:
        use_session(extractor, cookies)
        try:
            info = extractor.extract_info(item['url'], download=False)
        except Exception as error:
            if needs_login(platform, error):
                raise MusicError('A plataforma pediu login novamente. Analise o link em '
                                 'Capturar mídias para entrar.') from None
            raise
        chosen = None
        for entry in capture_audio.entries(info):
            if str(entry.get('id') or item['url'])[:200] == item.get('entry'):
                chosen = entry
                break
        if chosen is None:
            raise MusicError('O vídeo escolhido mudou. Analise a página novamente.')
        extractor.process_info(chosen)
    files = [path for path in directory.iterdir() if path.is_file()
             and path.suffix.lower().lstrip('.') in VIDEO_EXTENSIONS]
    if len(files) != 1:
        raise MusicError('A fonte não entregou um arquivo de vídeo utilizável.')
    return files[0]


def _ffmpeg(ffmpeg, arguments, timeout):
    return subprocess.run([str(ffmpeg), '-nostdin', '-hide_banner', *arguments],
                          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                          stderr=subprocess.PIPE, timeout=timeout,
                          creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))


def probe(ffmpeg, path):
    """(width, height) of the first picture stream, or (0, 0)."""
    if ffmpeg is None or not Path(ffmpeg).is_file():
        return 0, 0
    try:
        result = _ffmpeg(ffmpeg, ['-i', str(path)], 30)
    except (OSError, subprocess.SubprocessError):
        return 0, 0
    text = result.stderr.decode('utf-8', errors='replace')
    for line in text.splitlines():
        if 'Video:' in line:
            match = re.search(r'[ ,](\d{2,5})x(\d{2,5})[ ,\]]', line.split('Video:', 1)[1] + ' ')
            if match:
                return int(match.group(1)), int(match.group(2))
    return 0, 0


def _animated_webp(path):
    with open(path, 'rb') as source:
        head = source.read(32)
    return head[12:16] == b'VP8X' and len(head) > 20 and bool(head[20] & 0x02)


def resize(path, kind, limit, ffmpeg):
    """Reduces [path] to [limit] (16:9 equivalent height). Returns (path, note)."""
    width, height = probe(ffmpeg, path)
    if not limit or not width or equivalent(width, height) <= limit * 1.02:
        return path, ''
    extension = path.suffix.lower().lstrip('.')
    if kind == 'image' and (extension in ('gif', 'avif')
                            or (extension == 'webp' and _animated_webp(path))):
        return path, 'Resolução original mantida: este formato de foto não é reduzido.'
    factor = f'min(1\\,{limit}/max(min(iw\\,ih)\\,max(iw\\,ih)*9/16))'
    scale = f'scale=w=round(iw*{factor}/2)*2:h=-2'
    if kind == 'video':
        output = path.with_name(f'{path.stem}-reduced.mp4')
        arguments = ['-i', str(path), '-map', '0:v:0', '-map', '0:a:0?', '-vf', scale,
                     '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23',
                     '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '128k',
                     '-movflags', '+faststart', '-n', str(output)]
        emit('stage', message=f'Reduzindo o vídeo para {limit}p')
    else:
        target = 'png' if extension == 'png' else 'webp' if extension == 'webp' else 'jpg'
        output = path.with_name(f'{path.stem}-reduced.{target}')
        codec = {'png': ['-c:v', 'png'], 'webp': ['-c:v', 'libwebp', '-quality', '85'],
                 'jpg': ['-c:v', 'mjpeg', '-q:v', '3']}[target]
        arguments = ['-i', str(path), '-frames:v', '1', '-vf', scale, *codec,
                     '-n', str(output)]
        emit('stage', message=f'Reduzindo a foto para {limit}p')
    # The staging folder is the engine's own; a leftover output is not media.
    output.unlink(missing_ok=True)
    try:
        result = _ffmpeg(ffmpeg, ['-loglevel', 'error', *arguments], TRANSCODE_SECONDS)
        failed = result.returncode != 0
    except (OSError, subprocess.SubprocessError):
        failed = True
    if failed or not output.is_file() or output.stat().st_size < 100:
        output.unlink(missing_ok=True)
        return path, 'Resolução original mantida: não foi possível reduzir neste aparelho.'
    if output.stat().st_size >= path.stat().st_size:
        output.unlink()
        return path, 'Resolução original mantida: o arquivo reduzido não ficaria menor.'
    path.unlink()
    return output, ''


def download(request, control, ffmpeg=None):
    item = request.get('item')
    directory = Path(request.get('directory', ''))
    if not directory.is_absolute() or not directory.is_dir() or any(directory.iterdir()):
        raise MusicError('A pasta temporária precisa estar vazia.')
    if (not isinstance(item, dict) or item.get('kind') not in ('image', 'video')
            or item.get('via') not in ('direct', 'extractor')):
        raise MusicError('Mídia inválida.')
    page = page_url(request.get('pageUrl'))
    limit = max_height(request)
    item = {**item, 'url': page_url(item.get('url'))}
    if item['via'] == 'extractor' and item['kind'] != 'video':
        raise MusicError('Mídia inválida.')
    platform = login_platform(page)
    cookies = session_cookies(platform, request.get('session'))
    emit('stage', message='Recebendo a mídia escolhida')
    try:
        if item['via'] == 'direct':
            path = _direct(item, directory, control, page, cookies)
        else:
            path = _extracted(item, directory, control, page, cookies, platform, ffmpeg, limit)
        note = ''
        # Also when a platform has no format up to the limit; resize keeps
        # files that already fit untouched.
        if limit:
            path, note = resize(path, item['kind'], limit, ffmpeg)
        path = path.resolve()
        maximum = MAX_IMAGE_BYTES if item['kind'] == 'image' else MAX_VIDEO_BYTES
        if (not path.is_file() or not path.is_relative_to(directory.resolve())
                or not 100 <= path.stat().st_size <= maximum):
            raise MusicError('A fonte não entregou um arquivo utilizável.')
        width, height = probe(ffmpeg, path)
        return {'path': str(path), 'bytes': path.stat().st_size,
                'extension': path.suffix.lower().lstrip('.'),
                'width': width, 'height': height, 'note': note}
    except MusicError:
        raise
    except Exception:
        raise MusicError('Não foi possível receber esta mídia. Analise o link novamente '
                         'ou verifique o acesso ao conteúdo.') from None

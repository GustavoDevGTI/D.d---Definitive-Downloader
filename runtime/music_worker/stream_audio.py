"""Playable audio address of a YouTube, YouTube Music or SoundCloud song.

Used by "Ouvir" in Músicas → Pesquisar: nothing goes to the library. The
address is signed by the platform and expires after some hours, so the app
asks for it each time it plays. Android's player cannot read SoundCloud's
fragmented-MP4 HLS; there the stream is joined into a temporary m4a in the
folder the app gives, without re-encoding.
"""
from pathlib import Path
import re
import subprocess
from urllib.parse import parse_qs, urlparse

from yt_dlp import YoutubeDL
import capture_audio
from common import MusicError

MAX_URL = 8192
MAX_LOCAL_BYTES = 80 * 1024 * 1024
# Direct files first (m4a or mp3 over HTTPS); a segmented stream only when
# the platform offers nothing else.
FORMAT = ('bestaudio[ext=m4a][protocol^=http]/bestaudio[ext=mp3][protocol^=http]/'
          'bestaudio[protocol^=http]/bestaudio')


def page_for(kind, page):
    """The exact song page for [kind]; anything else is refused."""
    if not isinstance(page, str) or len(page) > 2048:
        raise MusicError('Endereço da música inválido.')
    parts = urlparse(page)
    if parts.scheme != 'https' or parts.username or parts.password or parts.port not in (None, 443):
        raise MusicError('Endereço da música inválido.')
    if kind in ('youtube', 'youtubeMusic'):
        host = 'www.youtube.com' if kind == 'youtube' else 'music.youtube.com'
        video = parse_qs(parts.query).get('v', [''])[0]
        if parts.hostname != host or parts.path != '/watch' or not re.fullmatch(r'[A-Za-z0-9_-]{11}', video):
            raise MusicError('Endereço da música inválido.')
        return f'https://{host}/watch?v={video}'
    if kind == 'soundcloud':
        if (parts.hostname != 'soundcloud.com' or parts.query or parts.fragment
                or not re.fullmatch(r'/[A-Za-z0-9_-]{1,200}/[A-Za-z0-9_-]{1,200}', parts.path)):
            raise MusicError('Endereço da música inválido.')
        return f'https://soundcloud.com{parts.path}'
    raise MusicError('Esta fonte não tem áudio para ouvir no app.')


def local_copy(url, directory, ffmpeg):
    """Joins a segmented stream into one m4a in [directory], without
    re-encoding, for players that cannot read fragmented-MP4 HLS (Android)."""
    folder = Path(directory)
    if not folder.is_absolute() or not folder.is_dir() or any(folder.iterdir()):
        raise MusicError('A pasta temporária precisa estar vazia.')
    if ffmpeg is None or not Path(ffmpeg).is_file():
        raise MusicError('O conversor de áudio não está disponível.')
    output = folder / 'listen.m4a'
    try:
        result = subprocess.run(
            [str(ffmpeg), '-nostdin', '-hide_banner', '-loglevel', 'error', '-i', url,
             '-vn', '-c', 'copy', '-movflags', '+faststart', '-n', str(output)],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=150, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        failed = result.returncode != 0
    except (OSError, subprocess.SubprocessError):
        failed = True
    if failed or not output.is_file() or not 1024 <= output.stat().st_size <= MAX_LOCAL_BYTES:
        output.unlink(missing_ok=True)
        raise MusicError('Não foi possível preparar o áudio desta versão. Abra a página para ouvir.')
    return output.resolve()


def stream_url(request, ffmpeg=None):
    kind = request.get('kind')
    page = page_for(kind, request.get('pageUrl'))
    options = capture_audio.options(flat=False)
    options['format'] = FORMAT
    try:
        with YoutubeDL(options) as extractor:
            info = extractor.extract_info(page, download=False)
    except Exception:
        raise MusicError('Não foi possível preparar o áudio desta versão. '
                         'Abra a página para ouvir.') from None
    if not isinstance(info, dict) or info.get('is_live') or info.get('live_status') in ('is_live', 'is_upcoming'):
        raise MusicError('Transmissões ao vivo não são tocadas no app.')
    if info.get('has_drm'):
        raise MusicError('Esta versão é protegida e não pode ser tocada no app.')
    chosen = info.get('requested_formats') or [info]
    url = chosen[0].get('url') if isinstance(chosen[0], dict) else None
    if not isinstance(url, str) or len(url) > MAX_URL or urlparse(url).scheme != 'https':
        raise MusicError('A plataforma não entregou um áudio que o app consiga tocar.')
    duration = info.get('duration')
    milliseconds = round(duration * 1000) if isinstance(duration, (int, float)) else 0
    if not 0 <= milliseconds <= capture_audio.MAX_DURATION:
        milliseconds = 0
    protocol = str(chosen[0].get('protocol') or '')[:40]
    if request.get('directory') and protocol.startswith('m3u8'):
        path = local_copy(url, request['directory'], ffmpeg)
        return {'path': str(path), 'durationMs': milliseconds, 'protocol': 'file', 'ext': 'm4a'}
    return {'url': url, 'durationMs': milliseconds, 'protocol': protocol,
            'ext': str(chosen[0].get('ext') or '')[:8]}

"""One bounded request per process. No browser profiles, token files or playlists."""
import importlib
import json
import logging
import os
from pathlib import Path
import sys
import traceback
from common import MusicError, clean_text, emit
from transfer_control import TransferControl
from runtime_paths import ffmpeg_path, android_health

logging.disable(logging.CRITICAL)

# Providers load only when an operation needs them: yt-dlp alone takes
# seconds to import, and a health check or a Deezer search does not use it.
PROVIDERS = ('deezer', 'youtube_music', 'soundcloud_catalog', 'soundcloud_audio',
             'capture_audio', 'capture_media', 'stream_audio', 'status_audio',
             'audio_files')


def preload():
    """A pre-started worker imports everything while it waits for a request."""
    for name in PROVIDERS:
        importlib.import_module(name)


def execute(request, control=None):
    operation = request.get('operation')
    if operation == 'health':
        return {'ready': True, 'protocol': 1, **android_health()}
    if operation == 'captureAnalyze':
        import capture_audio
        return capture_audio.analyze(request.get('url'), request.get('session'))
    if operation == 'mediaAnalyze':
        import capture_media
        return capture_media.analyze(request.get('url'), request.get('session'))
    if operation == 'mediaDownload':
        import capture_media
        return capture_media.download(request, control, ffmpeg_path())
    if operation == 'streamUrl':
        import stream_audio
        return stream_audio.stream_url(request, ffmpeg_path())
    if operation == 'extractAudio':
        import status_audio
        return status_audio.extract(request, ffmpeg_path())
    if operation == 'deezerConnect':
        import deezer
        session = deezer.DeezerSession(request.get('arl', ''))
        try:
            options = session.user()
            return {'connected': True, 'highQuality': bool(options.get('can_stream_hq') or options.get('web_sound_quality', {}).get('high'))}
        finally:
            session.close()
    if operation == 'search':
        query = request.get('query', '')
        if not isinstance(query, str) or not 2 <= len(query) <= 300:
            raise MusicError('A busca precisa de 2 a 300 caracteres.')
        if request.get('provider') == 'deezerFull':
            import deezer
            return {'candidates': deezer.search(query, clean_text(request.get('isrc')))}
        if request.get('provider') == 'youtubeMusic':
            import youtube_music
            return {'candidates': youtube_music.search(query)}
        if request.get('provider') == 'youtube':
            import youtube_music
            return {'candidates': youtube_music.search_videos(query)}
        if request.get('provider') == 'soundcloud':
            import soundcloud_catalog
            return {'candidates': soundcloud_catalog.search(query)}
        raise MusicError('Fonte musical inválida.')
    if operation == 'finishAudio':
        # The app received and decoded a Deezer track itself; only the FFmpeg
        # check, cover and tags run here. No account session reaches the engine.
        from audio_files import finish
        candidate = request.get('candidate', {})
        directory = Path(request.get('directory', ''))
        source = directory / 'received.mp3'
        if (not directory.is_absolute() or not directory.is_dir()
                or [entry.name for entry in directory.iterdir()] != ['received.mp3']
                or not source.is_file()):
            raise MusicError('A pasta temporária precisa conter só o áudio recebido.')
        if not isinstance(candidate, dict) or candidate.get('kind') != 'deezerFull':
            raise MusicError('Não é uma fonte de faixa completa.')
        import deezer
        deezer.page_track_id(candidate)
        ffmpeg = ffmpeg_path()
        if not ffmpeg.is_file():
            raise MusicError('O validador de áudio não foi instalado.')
        output_title = request.get('outputTitle', '')
        if not isinstance(output_title, str) or len(output_title) > 400 or any(ord(c)<32 for c in output_title):
            raise MusicError('Nome de saída inválido.')
        expected = int(request.get('expectedMs') or 0)
        if not 1000 <= expected <= 3600000:
            raise MusicError('Duração da faixa não confirmada.')
        actual = {key: clean_text(candidate.get(key)) for key in
                  ('kind', 'recordingType', 'title', 'artist', 'album', 'pageUrl', 'coverUrl', 'isrc')}
        actual.update(durationMs=int(candidate.get('durationMs') or 0), explicit=candidate.get('explicit'))
        return finish(source, actual, directory, ffmpeg, expected, output_title)
    if operation == 'download':
        from audio_files import finish
        candidate = request.get('candidate', {})
        directory = Path(request.get('directory', ''))
        if not directory.is_absolute() or not directory.is_dir() or any(directory.iterdir()):
            raise MusicError('A pasta temporária precisa estar vazia.')
        ffmpeg = ffmpeg_path()
        if not ffmpeg.is_file():
            raise MusicError('O validador de áudio não foi instalado.')
        output_title = request.get('outputTitle', '')
        if not isinstance(output_title, str) or len(output_title) > 400 or any(ord(c)<32 for c in output_title):
            raise MusicError('Nome de saída inválido.')
        expected = int(candidate.get('durationMs') or 0)
        if candidate.get('kind') == 'webAudio':
            import capture_audio
            if not 0 <= expected <= capture_audio.MAX_DURATION:
                raise MusicError('Duração de captura inválida.')
            source, actual = capture_audio.download(candidate, directory, control,
                                                    request.get('session'))
            return finish(source, actual, directory, ffmpeg, expected, output_title,
                          require_cover=False)
        if not 1000 <= expected <= 3600000:
            raise MusicError('Duração da faixa não confirmada.')
        if candidate.get('kind') in ('youtubeMusic', 'youtube'):
            import youtube_music
            source, actual = youtube_music.download(candidate, directory, ffmpeg, control, request.get('authorization', 'catalog'))
        elif candidate.get('kind') == 'deezerFull':
            import deezer
            session = deezer.DeezerSession(request.get('arl', ''))
            try:
                source, actual = session.download(candidate, directory, control)
            finally:
                session.close()
        elif candidate.get('kind') == 'soundcloud':
            import soundcloud_audio
            source, actual = soundcloud_audio.download(candidate, directory, ffmpeg, control)
        else:
            raise MusicError('Não é uma fonte de faixa completa.')
        return finish(source, actual, directory, ffmpeg, expected, output_title)
    raise MusicError('Operação musical inválida.')


def main():
    try:
        # Started ahead of its request (--warm, or DD_WARM on Android): import
        # the providers now, so the request runs as soon as it arrives.
        if '--warm' in sys.argv or os.environ.get('DD_WARM') == '1':
            preload()
        # A daemon waiting on BufferedReader holds its lock during interpreter
        # shutdown. Use the raw pipe for both the request and controls instead.
        input_stream = sys.stdin.buffer.raw
        line = input_stream.readline(32769)
        if not line or len(line) > 32768:
            raise MusicError('Requisição excedeu o limite.')
        request = json.loads(line)
        if not isinstance(request, dict):
            raise MusicError('Requisição inválida.')
        control = TransferControl()
        if request.get('operation') in ('download', 'mediaDownload'):
            control.listen(input_stream)
        result = execute(request, control)
        emit('result', result=result)
    except MusicError as error:
        emit('error', message=str(error))
        return 1
    except Exception as error:
        # Never echo exception text, account responses, cookies or signed URLs.
        causes=[]
        current=error
        for _ in range(6):
            causes.append({'type':type(current).__name__,'errno':getattr(current,'errno',None),'winerror':getattr(current,'winerror',None),
                           'missing_file':Path(current.filename).name if getattr(current,'filename',None) else None,
                           'frames':[{'file':Path(f.filename).name,'line':f.lineno,'function':f.name} for f in traceback.extract_tb(current.__traceback__)[-4:]]})
            next_error=getattr(current,'reason',None) or current.__cause__
            if not isinstance(next_error,BaseException):
                next_error=next((value for value in current.args if isinstance(value,BaseException)),None)
            if next_error is None or next_error is current:break
            current=next_error
        emit('diagnostic', category=type(error).__name__, frames=[
            {'file':Path(frame.filename).name,'line':frame.lineno,'function':frame.name}
            for frame in traceback.extract_tb(error.__traceback__)[-5:]],causes=causes)
        emit('error', message='A fonte musical não concluiu a operação. Confira a conexão e tente novamente.')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())

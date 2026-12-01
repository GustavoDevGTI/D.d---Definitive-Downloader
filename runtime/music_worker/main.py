"""One bounded request per process. No browser profiles, token files or playlists."""
import json
import logging
from pathlib import Path
import sys
import traceback
from common import MusicError, clean_text, emit
import deezer
import youtube_music
import soundcloud_catalog
import soundcloud_audio
import capture_audio
import capture_media
import stream_audio
import status_audio
from audio_files import finish
from transfer_control import TransferControl
from runtime_paths import ffmpeg_path, android_health

logging.disable(logging.CRITICAL)


def execute(request, control=None):
    operation = request.get('operation')
    if operation == 'captureAnalyze':
        return capture_audio.analyze(request.get('url'), request.get('session'))
    if operation == 'mediaAnalyze':
        return capture_media.analyze(request.get('url'), request.get('session'))
    if operation == 'mediaDownload':
        return capture_media.download(request, control, ffmpeg_path())
    if operation == 'streamUrl':
        return stream_audio.stream_url(request, ffmpeg_path())
    if operation == 'extractAudio':
        return status_audio.extract(request, ffmpeg_path())
    if operation == 'health':
        return {'ready': True, 'protocol': 1, **android_health()}
    if operation == 'deezerConnect':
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
            return {'candidates': deezer.search(query, clean_text(request.get('isrc')))}
        if request.get('provider') == 'youtubeMusic':
            return {'candidates': youtube_music.search(query)}
        if request.get('provider') == 'youtube':
            return {'candidates': youtube_music.search_videos(query)}
        if request.get('provider') == 'soundcloud':
            return {'candidates': soundcloud_catalog.search(query)}
        raise MusicError('Fonte musical inválida.')
    if operation == 'download':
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
            if not 0 <= expected <= capture_audio.MAX_DURATION:
                raise MusicError('Duração de captura inválida.')
            source, actual = capture_audio.download(candidate, directory, control,
                                                    request.get('session'))
            return finish(source, actual, directory, ffmpeg, expected, output_title,
                          require_cover=False)
        if not 1000 <= expected <= 3600000:
            raise MusicError('Duração da faixa não confirmada.')
        if candidate.get('kind') in ('youtubeMusic', 'youtube'):
            source, actual = youtube_music.download(candidate, directory, ffmpeg, control, request.get('authorization', 'catalog'))
        elif candidate.get('kind') == 'deezerFull':
            session = deezer.DeezerSession(request.get('arl', ''))
            try:
                source, actual = session.download(candidate, directory, control)
            finally:
                session.close()
        elif candidate.get('kind') == 'soundcloud':
            source, actual = soundcloud_audio.download(candidate, directory, ffmpeg, control)
        else:
            raise MusicError('Não é uma fonte de faixa completa.')
        return finish(source, actual, directory, ffmpeg, expected, output_title)
    raise MusicError('Operação musical inválida.')


def main():
    try:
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

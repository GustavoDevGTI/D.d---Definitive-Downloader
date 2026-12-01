import contextlib
import io
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

import capture_media
from common import MusicError

PNG = b'\x89PNG\r\n\x1a\n' + b'\x00' * 400
JPEG = b'\xff\xd8\xff\xe0' + b'\x00' * 400
MP4 = b'\x00\x00\x00\x18ftypmp42' + b'\x00' * 400

PAGE = b'''<!doctype html><html><head><title>Viagem &amp; fotos</title>
<meta property="og:image" content="/capa.jpg">
<link rel="icon" href="/favicon.ico"></head><body>
<img src="/foto-pequena.png" srcset="/foto-pequena.png 320w, /foto-grande.png 1280w" alt="Praia ao entardecer">
<img src="/capa.jpg" alt="repetida">
<img src="/pixel.gif" width="1" height="1">
<img src="/logo.svg">
<img src="data:image/png;base64,AAAA">
<img src="/icone.png" width="16" height="16">
<a href="/arquivos/passeio_de_barco.jpg">foto</a>
<img src="http://127.0.0.2:9/externa.png">
</body></html>'''


class Handler(BaseHTTPRequestHandler):
    routes = {
        '/': ('text/html; charset=utf-8', PAGE),
        '/capa.jpg': ('image/jpeg', JPEG),
        '/foto-grande.png': ('image/png', PNG),
        '/foto-pequena.png': ('image/png', PNG),
        '/arquivos/passeio_de_barco.jpg': ('image/jpeg', JPEG),
        '/falsa.jpg': ('image/jpeg', b'<html>nao e imagem</html>' * 20),
        '/so-imagem': ('image/png', PNG),
        '/clip.mp4': ('video/mp4', MP4),
        '/redireciona': ('', b''),
    }

    def do_GET(self):
        if self.path == '/redireciona':
            self.send_response(302)
            self.send_header('Location', 'http://127.0.0.2:9/interna.png')
            self.end_headers()
            return
        route = self.routes.get(self.path)
        if route is None:
            self.send_response(404)
            self.end_headers()
            return
        kind, body = route
        self.send_response(200)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class CaptureMediaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f'http://127.0.0.1:{cls.server.server_port}'

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        # The extractor finds no player on these fixture pages.
        patcher = mock.patch.object(capture_media, '_videos', return_value=([], ''))
        self.videos = patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        self.temp.cleanup()

    def quiet(self, action, *args, **kwargs):
        with contextlib.redirect_stdout(io.StringIO()):
            return action(*args, **kwargs)

    def staging(self):
        directory = self.root / f'out-{len(list(self.root.iterdir()))}'
        directory.mkdir()
        return directory

    def test_page_lists_photos_without_icons_and_repeats(self):
        result = self.quiet(capture_media.analyze, self.base + '/')
        urls = [item['url'] for item in result['items']]
        self.assertEqual(result['title'], 'Viagem & fotos')
        self.assertEqual(urls, [
            self.base + '/capa.jpg',
            self.base + '/foto-grande.png',
            self.base + '/arquivos/passeio_de_barco.jpg',
            'http://127.0.0.2:9/externa.png',
        ])
        titles = [item['title'] for item in result['items']]
        self.assertEqual(titles[1], 'Praia ao entardecer')
        self.assertEqual(titles[2], 'passeio de barco')
        self.assertTrue(all(item['kind'] == 'image' and item['via'] == 'direct'
                            for item in result['items']))
        self.assertEqual(len({item['id'] for item in result['items']}), 4)

    def test_address_that_is_a_photo_becomes_one_item(self):
        result = self.quiet(capture_media.analyze, self.base + '/so-imagem')
        self.assertEqual(len(result['items']), 1)
        self.assertEqual(result['items'][0]['kind'], 'image')

    def test_download_validates_the_photo_bytes(self):
        page = self.base + '/'
        item = {'kind': 'image', 'via': 'direct', 'url': self.base + '/foto-grande.png'}
        result = self.quiet(capture_media.download,
                            {'item': item, 'pageUrl': page, 'directory': str(self.staging())},
                            None)
        self.assertEqual(result['extension'], 'png')
        self.assertEqual(Path(result['path']).read_bytes(), PNG)
        fake = {'kind': 'image', 'via': 'direct', 'url': self.base + '/falsa.jpg'}
        with self.assertRaisesRegex(MusicError, 'não é uma foto'):
            self.quiet(capture_media.download,
                       {'item': fake, 'pageUrl': page, 'directory': str(self.staging())}, None)

    def test_direct_video_is_received_with_its_container(self):
        item = {'kind': 'video', 'via': 'direct', 'url': self.base + '/clip.mp4'}
        result = self.quiet(capture_media.download,
                            {'item': item, 'pageUrl': self.base + '/',
                             'directory': str(self.staging())}, None)
        self.assertEqual(result['extension'], 'mp4')

    def test_internal_addresses_from_another_host_are_refused(self):
        page = self.base + '/'
        for url in ('http://127.0.0.2:9/externa.png', self.base + '/redireciona'):
            item = {'kind': 'image', 'via': 'direct', 'url': url}
            with self.assertRaisesRegex(MusicError, 'endereço interno'):
                self.quiet(capture_media.download,
                           {'item': item, 'pageUrl': page, 'directory': str(self.staging())},
                           None)

    def test_download_needs_an_empty_folder_and_a_known_kind(self):
        page = self.base + '/'
        busy = self.staging()
        (busy / 'x').write_text('x')
        item = {'kind': 'image', 'via': 'direct', 'url': self.base + '/capa.jpg'}
        with self.assertRaisesRegex(MusicError, 'vazia'):
            capture_media.download({'item': item, 'pageUrl': page, 'directory': str(busy)}, None)
        for wrong in ({**item, 'kind': 'audio'}, {**item, 'via': 'extractor'},
                      {**item, 'url': 'file:///etc/passwd'}):
            with self.assertRaises(MusicError):
                capture_media.download(
                    {'item': wrong, 'pageUrl': page, 'directory': str(self.staging())}, None)

    def test_page_without_media_is_reported(self):
        Handler.routes['/vazia'] = ('text/html', b'<html><title>Nada</title><p>texto</p></html>')
        with self.assertRaisesRegex(MusicError, 'Nenhuma foto ou vídeo'):
            self.quiet(capture_media.analyze, self.base + '/vazia')

    def test_login_platform_asks_for_login(self):
        self.videos.return_value = (None, '')
        result = self.quiet(capture_media.analyze, 'https://www.instagram.com/p/abc/')
        self.assertEqual(result['loginRequired'], 'instagram')

    def test_result_fits_the_protocol_line(self):
        many = ''.join(f'<img src="/foto-{i:04d}-{"x" * 200}.jpg">' for i in range(400))
        Handler.routes['/muitas'] = ('text/html', f'<html><body>{many}</body></html>'.encode())
        result = self.quiet(capture_media.analyze, self.base + '/muitas')
        import json
        self.assertTrue(result['truncated'])
        self.assertLess(len(json.dumps(result).encode()), 30000)


class SignatureTests(unittest.TestCase):
    def test_known_signatures(self):
        self.assertEqual(capture_media.image_type(JPEG), 'jpg')
        self.assertEqual(capture_media.image_type(PNG), 'png')
        self.assertEqual(capture_media.image_type(b'RIFF\x00\x00\x00\x00WEBPVP8 '), 'webp')
        self.assertEqual(capture_media.image_type(b'\x00\x00\x00\x1cftypavif'), 'avif')
        self.assertIsNone(capture_media.image_type(b'<html>'))
        self.assertEqual(capture_media.video_type(MP4), 'mp4')
        self.assertEqual(capture_media.video_type(b'\x1a\x45\xdf\xa3\x00'), 'webm')
        self.assertIsNone(capture_media.video_type(PNG))



class ResolutionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from runtime_paths import ffmpeg_path
        cls.ffmpeg = ffmpeg_path()
        if not Path(cls.ffmpeg).is_file():
            raise unittest.SkipTest('FFmpeg indisponível')

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def generate(self, name, source, *extra):
        path = self.root / name
        capture_media._ffmpeg(self.ffmpeg, ['-loglevel', 'error', '-f', 'lavfi', '-i', source,
                                            *extra, str(path)], 60)
        self.assertTrue(path.is_file())
        return path

    def quiet(self, action, *args):
        with contextlib.redirect_stdout(io.StringIO()):
            return action(*args)

    def test_labels_use_the_16_9_equivalent(self):
        self.assertEqual(capture_media.tier(capture_media.equivalent(3840, 2160)), 2160)
        self.assertEqual(capture_media.tier(capture_media.equivalent(1920, 800)), 1080)
        self.assertEqual(capture_media.tier(capture_media.equivalent(1080, 1920)), 1080)
        self.assertEqual(capture_media.tier(capture_media.equivalent(426, 240)), 240)
        self.assertEqual(capture_media.tier(capture_media.equivalent(256, 144)), 144)

    def test_limits_go_from_4k_to_144p(self):
        for value in (0, 2160, 1440, 1080, 720, 480, 360, 240, 144):
            self.assertEqual(capture_media.max_height({'maxHeight': value}), value)
        for wrong in (4320, 244, 1000, -1, '720', 720.0, True):
            with self.assertRaises(MusicError):
                capture_media.max_height({'maxHeight': wrong})

    def test_qualities_from_platform_formats(self):
        formats = [
            {'vcodec': 'none', 'acodec': 'opus', 'filesize': 1000},
            {'vcodec': 'avc1', 'acodec': 'none', 'width': 3840, 'height': 2160, 'filesize': 90000, 'tbr': 9},
            {'vcodec': 'avc1', 'acodec': 'none', 'width': 1920, 'height': 1080, 'filesize': 30000, 'tbr': 3},
            {'vcodec': 'vp9', 'acodec': 'none', 'width': 1920, 'height': 1080, 'filesize': 20000, 'tbr': 2},
            {'vcodec': 'avc1', 'acodec': 'mp4a', 'width': 640, 'height': 360, 'tbr': 1},
            {'vcodec': 'avc1', 'acodec': 'none', 'width': 256, 'height': 144, 'filesize_approx': 500},
        ]
        self.assertEqual(capture_media._qualities(formats, 10),
                         [[2160, 91000], [1080, 31000], [360, 1250], [144, 1500]])
        self.assertEqual(capture_media._qualities(None), [])

    def test_photo_is_reduced_without_distortion(self):
        photo = self.generate('foto.jpg', 'testsrc=size=3840x2160', '-frames:v', '1')
        path, note = self.quiet(capture_media.resize, photo, 'image', 720, self.ffmpeg)
        self.assertEqual(note, '')
        self.assertEqual(capture_media.probe(self.ffmpeg, path), (1280, 720))
        self.assertFalse(photo.exists())

    def test_video_is_reduced_and_small_ones_are_kept(self):
        video = self.generate('clip.mp4', 'testsrc=size=1920x1080:rate=10', '-t', '1',
                              '-c:v', 'libx264', '-crf', '0', '-pix_fmt', 'yuv420p')
        path, note = self.quiet(capture_media.resize, video, 'video', 480, self.ffmpeg)
        self.assertEqual(note, '')
        self.assertEqual(path.name, 'clip-reduced.mp4')
        self.assertEqual(capture_media.probe(self.ffmpeg, path), (854, 480))
        kept, note = self.quiet(capture_media.resize, path, 'video', 720, self.ffmpeg)
        self.assertEqual((kept, note), (path, ''))

    def test_vertical_video_keeps_its_orientation(self):
        video = self.generate('vertical.mp4', 'testsrc=size=1080x1920:rate=10', '-t', '1',
                              '-c:v', 'libx264', '-crf', '0', '-pix_fmt', 'yuv420p')
        path, _ = self.quiet(capture_media.resize, video, 'video', 720, self.ffmpeg)
        self.assertEqual(capture_media.probe(self.ffmpeg, path), (720, 1280))

    def test_platform_without_a_format_up_to_the_limit_is_reduced(self):
        staging = self.root / 'staging'
        staging.mkdir()
        source = self.generate('fonte.mp4', 'testsrc=size=1920x1080:rate=10', '-t', '1',
                               '-c:v', 'libx264', '-crf', '0', '-pix_fmt', 'yuv420p')

        def extracted(item, directory, *args):
            target = directory / 'media.mp4'
            target.write_bytes(source.read_bytes())
            return target

        request = {'item': {'kind': 'video', 'via': 'extractor', 'url': 'https://example.org/v',
                            'entry': 'v'},
                   'pageUrl': 'https://example.org/v', 'directory': str(staging), 'maxHeight': 480}
        with mock.patch.object(capture_media, '_extracted', side_effect=extracted):
            result = self.quiet(capture_media.download, request, None, self.ffmpeg)
        self.assertEqual((result['width'], result['height'], result['note']), (854, 480, ''))

    def test_gif_keeps_the_original(self):
        gif = self.generate('anim.gif', 'testsrc=size=1920x1080:rate=5', '-t', '0.4')
        path, note = self.quiet(capture_media.resize, gif, 'image', 360, self.ffmpeg)
        self.assertEqual(path, gif)
        self.assertIn('original mantida', note)


if __name__ == '__main__':
    unittest.main()

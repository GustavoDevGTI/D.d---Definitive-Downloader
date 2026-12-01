import unittest
from unittest import mock

import stream_audio
from common import MusicError


class FakeYoutubeDL:
    info = {}
    asked = []

    def __init__(self, options):
        self.options = options

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def extract_info(self, url, download):
        FakeYoutubeDL.asked.append((url, download, self.options['format']))
        return FakeYoutubeDL.info


class StreamAudioTests(unittest.TestCase):
    def setUp(self):
        FakeYoutubeDL.asked = []
        patcher = mock.patch.object(stream_audio, 'YoutubeDL', FakeYoutubeDL)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_pages_are_checked_per_source(self):
        self.assertEqual(stream_audio.page_for('youtube', 'https://www.youtube.com/watch?v=abcdefghijk&t=3'),
                         'https://www.youtube.com/watch?v=abcdefghijk')
        self.assertEqual(stream_audio.page_for('youtubeMusic', 'https://music.youtube.com/watch?v=abcdefghijk'),
                         'https://music.youtube.com/watch?v=abcdefghijk')
        self.assertEqual(stream_audio.page_for('soundcloud', 'https://soundcloud.com/banda/faixa'),
                         'https://soundcloud.com/banda/faixa')
        for kind, page in [
            ('youtube', 'https://music.youtube.com/watch?v=abcdefghijk'),
            ('youtube', 'http://www.youtube.com/watch?v=abcdefghijk'),
            ('youtube', 'https://www.youtube.com/watch?v=curto'),
            ('soundcloud', 'https://soundcloud.com/banda/faixa?secret=1'),
            ('soundcloud', 'https://evil.example/banda/faixa'),
            ('deezerFull', 'https://www.deezer.com/track/1'),
            ('youtube', 'https://user:pw@www.youtube.com/watch?v=abcdefghijk'),
        ]:
            with self.assertRaises(MusicError, msg=page):
                stream_audio.page_for(kind, page)

    def test_direct_audio_address_is_returned_without_downloading(self):
        FakeYoutubeDL.info = {'url': 'https://rr1.googlevideo.com/videoplayback?x=1',
                              'duration': 201.4, 'protocol': 'https', 'ext': 'm4a'}
        result = stream_audio.stream_url({'kind': 'youtubeMusic',
                                          'pageUrl': 'https://music.youtube.com/watch?v=abcdefghijk'})
        self.assertEqual(result, {'url': 'https://rr1.googlevideo.com/videoplayback?x=1',
                                  'durationMs': 201400, 'protocol': 'https', 'ext': 'm4a'})
        url, download, chosen = FakeYoutubeDL.asked[0]
        self.assertEqual((url, download), ('https://music.youtube.com/watch?v=abcdefghijk', False))
        self.assertTrue(chosen.startswith('bestaudio[ext=m4a][protocol^=http]'))

    def test_live_protected_and_unusable_audio_are_refused(self):
        page = {'kind': 'soundcloud', 'pageUrl': 'https://soundcloud.com/banda/faixa'}
        for info in ({'is_live': True, 'url': 'https://x.example/a'},
                     {'has_drm': True, 'url': 'https://x.example/a'},
                     {'url': 'http://x.example/a'},
                     {'url': ''}):
            FakeYoutubeDL.info = info
            with self.assertRaises(MusicError, msg=info):
                stream_audio.stream_url(page)


if __name__ == '__main__':
    unittest.main()

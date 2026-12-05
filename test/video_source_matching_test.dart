// Same-song matching must not reject a real video just because its title
// carries extra uploader credits, handles, or formatting noise.

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

SpotubeFullTrackObject _track() => SpotubeFullTrackObject(
      id: 't1',
      name: 'Pyari Amaanat',
      externalUri: 'https://example.test/track/t1',
      artists: <SpotubeSimpleArtistObject>[
        SpotubeSimpleArtistObject(
          id: 'a1',
          name: 'Arpit Bala',
          externalUri: 'https://example.test/artist/a1',
        ),
      ],
      album: SpotubeSimpleAlbumObject(
        id: 'al1',
        name: 'A',
        externalUri: 'https://example.test/album/al1',
        artists: const <SpotubeSimpleArtistObject>[],
        albumType: SpotubeAlbumType.album,
      ),
      durationMs: 189000,
      isrc: 'TEST00000001',
      explicit: false,
    );

VideoCandidate _classify(String title, {String author = 'Arpit Bala'}) =>
    VideoSourceResolver().classify(
      track: _track(),
      result: YouTubeSearchResult(
        id: 'vid',
        title: title,
        author: author,
        duration: const Duration(seconds: 189),
      ),
      engine: 'test',
      artistNames: const <String>['arpit bala'],
    );

SpotubeFullTrackObject _track2({
  String name = 'Baby',
  List<String> artists = const ['Justin Bieber'],
  int durationMs = 215000,
}) =>
    SpotubeFullTrackObject(
      id: 'baby',
      name: name,
      externalUri: 'https://open.spotify.com/track/x',
      artists: artists
          .map((n) => SpotubeSimpleArtistObject(
                id: n.toLowerCase().replaceAll(' ', '-'),
                name: n,
                externalUri: 'https://example.test/artist/1',
              ))
          .toList(),
      album: SpotubeSimpleAlbumObject(
        id: 'al',
        name: 'Baby',
        externalUri: 'https://example.test/album/1',
        artists: const [],
        albumType: SpotubeAlbumType.album,
      ),
      durationMs: durationMs,
      isrc: 'TEST00000002',
      explicit: false,
    );

SpotubeFullTrackObject _nathuli() => SpotubeFullTrackObject(
      id: '25Tdd3LxbvH2sqhb2ZqHmP',
      name: 'Nathuli',
      externalUri: 'https://open.spotify.com/track/25Tdd3LxbvH2sqhb2ZqHmP',
      artists: [
        SpotubeSimpleArtistObject(
          id: 'slay',
          name: 'Slay™',
          externalUri: 'https://example.test/artist/slay',
        ),
        SpotubeSimpleArtistObject(
          id: 'faraz',
          name: 'Faraz',
          externalUri: 'https://example.test/artist/faraz',
        ),
      ],
      album: SpotubeSimpleAlbumObject(
        id: 'al-nathuli',
        name: 'Nathuli',
        externalUri: 'https://example.test/album/nathuli',
        artists: const [],
        albumType: SpotubeAlbumType.single,
      ),
      durationMs: 176393,
      isrc: 'TEST00000003',
      explicit: false,
    );

void main() {
  test('official music video with extra credits is accepted', () {
    final c = _classify(
      'Pyari Amaanat - Arpit Bala, @aodgotit, @angadsvirk (Official Music Video)',
      author: 'aodgotit',
    );
    expect(c.matchKind.acceptable, isTrue);
  });

  test('a plain official video is accepted', () {
    expect(
      _classify('Pyari Amaanat - Arpit Bala (Official Music Video)')
          .matchKind
          .acceptable,
      isTrue,
    );
  });

  test('an altered version is still rejected', () {
    expect(_classify('Pyari Amaanat (Karaoke Cover)').matchKind,
        VideoMatchKind.wrong);
    expect(_classify('Pyari Amaanat - slowed + reverb').matchKind,
        VideoMatchKind.wrong);
    expect(_classify('Pyari Amaanat Remix').matchKind, VideoMatchKind.wrong);
    expect(_classify('Pyari Amaanat (Female Version)').matchKind,
        VideoMatchKind.wrong);
    expect(_classify('Pyari Amaanat (Vocals Only)').matchKind,
        VideoMatchKind.wrong);
  });

  test('a provably different song is not accepted', () {
    expect(
        _classify('Dance Monkey (Official Music Video)').matchKind.acceptable,
        isFalse);
  });

  test('featured credit is not a different song ("Baby ft. Ludacris")', () {
    // A plugin that only lists the lead artist must not lose the real video.
    final c = VideoSourceResolver().classify(
      track: _track2(),
      result: const YouTubeSearchResult(
        id: 'kffacxfA7G4',
        title: 'Justin Bieber - Baby ft. Ludacris',
        author: 'Justin Bieber',
        duration: Duration(seconds: 220),
      ),
      engine: 'test',
      artistNames: const ['justin bieber'],
    );
    expect(c.matchKind, VideoMatchKind.officialMusicVideo);
    expect(c.matchKind.acceptable, isTrue);
  });

  test('a different song sharing the word is not accepted', () {
    final c = VideoSourceResolver().classify(
      track: _track2(),
      result: const YouTubeSearchResult(
        id: 'x',
        title: 'Baby-Baby-Baby',
        author: 'TLC',
        duration: Duration(seconds: 316),
      ),
      engine: 'test',
      artistNames: const ['justin bieber', 'ludacris'],
    );
    expect(c.matchKind.acceptable, isFalse);
  });

  test('a "- Topic" art track is ranked as still audio, not footage', () {
    // Auto-generated artist channels publish the album audio with one static
    // image (a square 360x360 stream). Their plain title used to score as a
    // music video, so they could lead the probe list over a real video.
    final c = VideoSourceResolver().classify(
      track: _track2(),
      result: const YouTubeSearchResult(
        id: 'GqWYJT-iMTw',
        title: 'Baby',
        author: 'Justin Bieber - Topic',
        duration: Duration(seconds: 219),
      ),
      engine: 'test',
      artistNames: const ['justin bieber'],
    );
    expect(c.matchKind, VideoMatchKind.officialAudioOrStill);
    expect(c.matchKind.acceptable, isTrue);
  });

  test('the official video outranks the Topic art track', () async {
    final resolver = VideoSourceResolver();
    final candidates = await resolver.resolve(
      _track2(),
      <YouTubeEngine>[
        _FixedSearch(const [
          YouTubeSearchResult(
            id: 'GqWYJT-iMTw',
            title: 'Baby',
            author: 'Justin Bieber - Topic',
            duration: Duration(seconds: 219),
          ),
          YouTubeSearchResult(
            id: 'kffacxfA7G4',
            title: 'Justin Bieber - Baby ft. Ludacris',
            author: 'Justin Bieber',
            duration: Duration(seconds: 220),
          ),
        ]),
      ],
    );

    expect(candidates.first.videoId, 'kffacxfA7G4');
    expect(candidates.map((c) => c.videoId), contains('GqWYJT-iMTw'));
  });

  test('queries strip trademark symbols from the track and artist', () {
    final nathuliQueries = VideoSourceResolver().queriesFor(_nathuli());
    expect(nathuliQueries.first, 'Nathuli Slay');
    expect(nathuliQueries, everyElement(isNot(contains('™'))));

    final titledQueries = VideoSourceResolver().queriesFor(
      _track2(name: 'Song™', artists: const ['Artist®']),
    );
    expect(titledQueries.first, 'Song Artist');
    expect(titledQueries, everyElement(isNot(contains('™'))));
    expect(titledQueries, everyElement(isNot(contains('®'))));
  });

  test('a trademarked artist does not hide the real music video', () {
    final c = VideoSourceResolver().classify(
      track: _nathuli(),
      result: const YouTubeSearchResult(
        id: 'QQZSNUV0fT4',
        title: 'Nathuli - Slay | Faraz | Music video | 2026 | ARTISTTAAN',
        author: 'ARTISTTAAN',
        duration: Duration(seconds: 178),
      ),
      engine: 'test',
      artistNames: const ['slay™', 'faraz'],
    );

    expect(c.matchKind, VideoMatchKind.musicVideo);
    expect(c.matchKind.acceptable, isTrue);
    expect(c.artistInTitle, isTrue);
  });

  test('the real upload outranks the trademarked Topic art track', () async {
    final candidates = await VideoSourceResolver().resolve(
      _nathuli(),
      <YouTubeEngine>[
        _FixedSearch(const [
          YouTubeSearchResult(
            id: 'WFKi9X6YHXk',
            title: 'Nathuli',
            author: 'Slay™ - Topic',
            duration: Duration(seconds: 177),
          ),
          YouTubeSearchResult(
            id: 'QQZSNUV0fT4',
            title: 'Nathuli - Slay | Faraz | Music video | 2026 | ARTISTTAAN',
            author: 'ARTISTTAAN',
            duration: Duration(seconds: 178),
          ),
        ]),
      ],
    );

    expect(candidates.first.videoId, 'QQZSNUV0fT4');
    expect(candidates.map((c) => c.videoId), contains('WFKi9X6YHXk'));
  });

  test('a film-credit parenthetical still matches the music video', () {
    final track = _track2(
      name: 'Janiye (from the Netflix Film "Chor Nikal Ke Bhaga")',
      artists: const ['Vishal Mishra', 'Rashmeet Kaur'],
      durationMs: 223000,
    );
    final c = VideoSourceResolver().classify(
      track: track,
      result: const YouTubeSearchResult(
        id: 'janiye',
        title:
            'Janiye | Music Video | Chor Nikal Ke Bhaga | Vishal Mishra, Rashmeet Kaur | Netflix India',
        author: 'Netflix India',
        duration: Duration(seconds: 214),
      ),
      engine: 'test',
      artistNames: const ['vishal mishra', 'rashmeet kaur'],
    );

    expect(c.matchKind.acceptable, isTrue);
  });

  test('a formatting suffix does not hide the official upload', () {
    final track = _track2(
      name: "Everybody (Backstreet's Back) - Radio Edit",
      artists: const ['Backstreet Boys'],
      durationMs: 225000,
    );
    final c = VideoSourceResolver().classify(
      track: track,
      result: const YouTubeSearchResult(
        id: 'everybody',
        title:
            "Backstreet Boys - Everybody (Backstreet's Back) (Official Video)",
        author: 'Backstreet Boys',
        duration: Duration(seconds: 225),
      ),
      engine: 'test',
      artistNames: const ['backstreet boys'],
    );

    expect(c.matchKind, VideoMatchKind.officialMusicVideo);
    expect(c.matchKind.acceptable, isTrue);
  });

  test('a different song with a repeated title word is still rejected', () {
    final c = VideoSourceResolver().classify(
      track: _track2(durationMs: 316000),
      result: const YouTubeSearchResult(
        id: 'baby-baby-baby',
        title: 'Baby-Baby-Baby',
        author: 'TLC',
        duration: Duration(seconds: 316),
      ),
      engine: 'test',
      artistNames: const ['justin bieber', 'ludacris'],
    );

    expect(c.matchKind.acceptable, isFalse);
  });

  test('a similar title on another recording is still rejected', () {
    final c = VideoSourceResolver().classify(
      track: _track2(
        name: 'Love Me',
        artists: const ['The Artist'],
        durationMs: 180000,
      ),
      result: const YouTubeSearchResult(
        id: 'live-me',
        title: 'The Artist - Live Me (Official Video)',
        author: 'The Artist',
        duration: Duration(seconds: 180),
      ),
      engine: 'test',
      artistNames: const ['the artist'],
    );

    expect(c.matchKind.acceptable, isFalse);
  });

  test('spelling variant in title does not reject the official video', () {
    // Official title "AMAANAT" vs track "Amanat", artist still proves identity.
    final c = VideoSourceResolver().classify(
      track: _track2(
        name: 'Pyari Amanat',
        artists: const ['Arpit Bala'],
        durationMs: 211000,
      ),
      result: const YouTubeSearchResult(
        id: 'x',
        title: 'PYARI AMAANAT - Arpit Bala (Official Music Video)',
        author: 'Arpit Bala',
        duration: Duration(seconds: 211),
      ),
      engine: 'test',
      artistNames: const ['arpit bala'],
    );
    expect(c.matchKind, VideoMatchKind.officialMusicVideo);
    expect(c.matchKind.acceptable, isTrue);
  });

  test('a provably different song is still rejected with fuzzy matching', () {
    // Repeated-word guard must survive spelling normalisation.
    final c = VideoSourceResolver().classify(
      track: _track2(durationMs: 316000),
      result: const YouTubeSearchResult(
        id: 'x',
        title: 'Baby-Baby-Baby',
        author: 'TLC',
        duration: Duration(seconds: 316),
      ),
      engine: 'test',
      artistNames: const ['justin bieber'],
    );
    expect(c.matchKind, VideoMatchKind.wrong);
  });

  test('an auto-generated art track on the artist channel is still not footage',
      () {
    final c = VideoSourceResolver().classify(
      track: _track2(),
      result: const YouTubeSearchResult(
        id: 'art',
        title: 'Baby',
        author: 'Justin Bieber',
        description: 'Provided to YouTube by Label\nBaby · Justin Bieber',
        duration: Duration(seconds: 219),
      ),
      engine: 'test',
      artistNames: const ['justin bieber'],
    );
    expect(c.matchKind, VideoMatchKind.officialAudioOrStill);
  });

  test('artist-channel instrumental does not outrank the official MV',
      () async {
    // Real rows for "Pyari Amaanat" (Arpit Bala). The artist channel uploads
    // both; the instrumental's 189s runtime matches the Spotify track, so the
    // duration bonus used to put it first even though it is not the song.
    final track = SpotubeFullTrackObject(
      id: 'pyari',
      name: 'Pyari Amaanat',
      externalUri: 'https://example.test/track/pyari',
      artists: <SpotubeSimpleArtistObject>[
        SpotubeSimpleArtistObject(
          id: 'arpit',
          name: 'Arpit Bala',
          externalUri: 'https://example.test/artist/arpit',
        ),
        SpotubeSimpleArtistObject(
          id: 'aod',
          name: 'A.O.D.',
          externalUri: 'https://example.test/artist/aod',
        ),
        SpotubeSimpleArtistObject(
          id: 'angad',
          name: 'Angad Virk',
          externalUri: 'https://example.test/artist/angad',
        ),
      ],
      album: SpotubeSimpleAlbumObject(
        id: 'al-pyari',
        name: 'Pyari Amaanat',
        externalUri: 'https://example.test/album/pyari',
        artists: const <SpotubeSimpleArtistObject>[],
        albumType: SpotubeAlbumType.single,
      ),
      durationMs: 188571,
      isrc: 'TEST00000004',
      explicit: false,
    );
    const artistNames = <String>['arpit bala', 'a.o.d.', 'angad virk'];

    final resolver = VideoSourceResolver();
    final instrumental = resolver.classify(
      track: track,
      result: const YouTubeSearchResult(
        id: '79W6SuQr8WU',
        title: 'Pyari Amaanat (Instrumental Version)',
        author: 'Arpit Bala',
        duration: Duration(seconds: 189),
      ),
      engine: 'test',
      artistNames: artistNames,
    );
    expect(instrumental.matchKind, VideoMatchKind.wrong);

    final candidates = await resolver.resolve(
      track,
      <YouTubeEngine>[
        _FixedSearch(const [
          YouTubeSearchResult(
            id: '79W6SuQr8WU',
            title: 'Pyari Amaanat (Instrumental Version)',
            author: 'Arpit Bala',
            duration: Duration(seconds: 189),
          ),
          YouTubeSearchResult(
            id: 'pn7-ZM81hQM',
            title:
                'PYARI AMAANAT - Arpit Bala, @aodgotit, @angadsvirk (Official Music Video)',
            author: 'Arpit Bala',
            duration: Duration(seconds: 211),
          ),
        ]),
      ],
    );

    expect(candidates.first.videoId, 'pn7-ZM81hQM');
    expect(candidates.map((c) => c.videoId), isNot(contains('79W6SuQr8WU')));
  });

  test('an official video with a cast credit beats the artist lyric video',
      () async {
    // Real rows for "Nadaaniyan" (Akshath). "Aisha Ahmed" is the actor in the
    // video, not a different song, so the official video must not be rejected
    // in favour of the artist's lyric video.
    final track = _track2(
      name: 'nadaaniyan',
      artists: const ['Akshath'],
      durationMs: 171063,
    );
    final candidates = await VideoSourceResolver().resolve(
      track,
      <YouTubeEngine>[
        _FixedSearch(const [
          YouTubeSearchResult(
            id: 'gPpQNzQP6gE',
            title: 'Akshath - Nadaaniyan (Official Video) Aisha Ahmed',
            author: 'Akshath',
            duration: Duration(seconds: 170),
          ),
          YouTubeSearchResult(
            id: 'cBO4sCcU_2s',
            title: 'Akshath - Nadaaniyan (Official Lyric Video)',
            author: 'Akshath',
            duration: Duration(seconds: 173),
          ),
        ]),
      ],
    );

    expect(candidates.first.videoId, 'gPpQNzQP6gE');
    expect(candidates.first.matchKind, VideoMatchKind.officialMusicVideo);
    expect(
      candidates.singleWhere((c) => c.videoId == 'cBO4sCcU_2s').matchKind,
      VideoMatchKind.realFootage,
    );
  });

  test('a track whose own name is an edition word keeps its official video',
      () {
    final cover = VideoSourceResolver().classify(
      track: _track2(
        name: 'Cover Me',
        artists: const ['The Artist'],
        durationMs: 180000,
      ),
      result: const YouTubeSearchResult(
        id: 'cover-me',
        title: 'The Artist - Cover Me (Official Video)',
        author: 'The Artist',
        duration: Duration(seconds: 180),
      ),
      engine: 'test',
      artistNames: const ['the artist'],
    );
    expect(cover.matchKind, VideoMatchKind.officialMusicVideo);

    final live = VideoSourceResolver().classify(
      track: _track2(
        name: 'Live Forever',
        artists: const ['The Artist'],
        durationMs: 200000,
      ),
      result: const YouTubeSearchResult(
        id: 'live-forever',
        title: 'The Artist - Live Forever (Official Video)',
        author: 'The Artist',
        duration: Duration(seconds: 200),
      ),
      engine: 'test',
      artistNames: const ['the artist'],
    );
    expect(live.matchKind, VideoMatchKind.officialMusicVideo);
  });

  test('a word before the title still marks a different song', () {
    // The post-title credit allowance must not let "Meri Pyaari Amanat" pass
    // as "Pyari Amaanat".
    final c = VideoSourceResolver().classify(
      track: _track2(
        name: 'Pyari Amaanat',
        artists: const ['Arpit Bala'],
        durationMs: 188571,
      ),
      result: const YouTubeSearchResult(
        id: 'meri',
        title: 'Meri Pyaari Amanat',
        author: 'Arpit Bala',
        duration: Duration(seconds: 189),
      ),
      engine: 'test',
      artistNames: const ['arpit bala'],
    );
    expect(c.matchKind, VideoMatchKind.wrong);
  });
}

class _FixedSearch implements YouTubeEngine {
  _FixedSearch(this.rows);

  final List<YouTubeSearchResult> rows;

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) async => rows;

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) =>
      throw UnimplementedError();

  @override
  Future<Video> getVideo(String videoId) => throw UnimplementedError();

  @override
  Future<StreamManifest> getStreamManifest(String videoId) =>
      throw UnimplementedError();
}

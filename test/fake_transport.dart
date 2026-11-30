import 'dart:convert';

import 'package:lt_core/lt_core.dart' as core;

/// Serves canned Innertube responses so the app can be exercised without a
/// network: the parsers, the mapping layer and the widgets are all the real
/// ones, only the socket is fake.
class FakeTransport implements core.HttpTransport {
  FakeTransport({this.fail = false});

  bool fail;
  final List<String> calls = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 5),
    bool followRedirects = true,
  }) async {
    calls.add(uri.toString());
    if (fail) throw core.InnertubeException('offline', 0);

    final path = uri.path;
    if (path.contains('/watch')) {
      return const core.HttpResponse(200, _watchPage, {});
    }
    if (path.endsWith('/player')) {
      return core.HttpResponse(200, jsonEncode(playerResponse), const {});
    }
    if (uri.path.contains('complete/search') ||
        uri.host.contains('suggestqueries')) {
      return const core.HttpResponse(
        200,
        '["liq",["liquid glass","liquid"],[]]',
        {},
      );
    }
    if (path.endsWith('/search')) {
      return core.HttpResponse(200, jsonEncode(searchResponse), const {});
    }
    if (path.endsWith('/browse') &&
        body != null &&
        body.contains('PLTESTPLAYLIST01')) {
      return core.HttpResponse(200, jsonEncode(playlistResponse), const {});
    }
    if (path.endsWith('/browse')) {
      return core.HttpResponse(200, jsonEncode(channelResponse), const {});
    }
    if (path.endsWith('/next')) {
      return core.HttpResponse(200, jsonEncode(nextResponse), const {});
    }
    if (uri.host.contains('trends.google.com')) {
      return const core.HttpResponse(200, trendsFeed, {});
    }
    if (uri.path.contains('feeds/videos.xml')) {
      return const core.HttpResponse(200, rss, {});
    }
    if (uri.host.contains('sponsor.ajay.app')) {
      return core.HttpResponse(
        200,
        jsonEncode([
          {
            'videoID': 'TESTVIDEO01',
            'segments': [
              {
                'UUID': 'seg-1',
                'category': 'sponsor',
                'segment': [0.0, 12.5],
                'votes': 4,
                'actionType': 'skip',
              },
            ],
          },
        ]),
        const {},
      );
    }
    return const core.HttpResponse(404, '{}', {});
  }

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      throw UnimplementedError();

  /// Google Trends' daily RSS, cut down to three items but otherwise exactly the
  /// document the service returns (`ht:` namespace, escaped entities, a channel
  /// title that must not be mistaken for a trend).
  static const trendsFeed = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<rss xmlns:ht="https://trends.google.com/trending/rss" version="2.0">
  <channel>
    <title>Daily Search Trends</title>
    <item>
      <title>everton vs liverpool</title>
      <ht:approx_traffic>500+</ht:approx_traffic>
    </item>
    <item>
      <title>mitchell marsh</title>
      <ht:approx_traffic>200+</ht:approx_traffic>
    </item>
    <item>
      <title>goa vs kerala blasters</title>
      <ht:approx_traffic>100+</ht:approx_traffic>
    </item>
  </channel>
</rss>
''';

  static const _watchPage =
      'var x = {"INNERTUBE_API_KEY":"FAKE_KEY","INNERTUBE_CLIENT_VERSION":"2.20261125.00.00","VISITOR_DATA":"FAKE_VISITOR"};';

  static final playerResponse = {
    'playabilityStatus': {'status': 'OK'},
    'videoDetails': {
      'videoId': 'TESTVIDEO01',
      'title': 'A Test Video',
      'author': 'Test Channel',
      'channelId': 'UCtestchannel0000000000',
      'lengthSeconds': '213',
      'viewCount': '12345',
      'isLiveContent': false,
    },
    'streamingData': {
      'adaptiveFormats': [
        {
          'itag': 137,
          'url': 'https://example.com/v-1080.mp4',
          'mimeType': 'video/mp4; codecs="avc1.640028"',
          'qualityLabel': '1080p',
          'fps': 30,
          'bitrate': 4000000,
          'contentLength': '1000',
        },
        {
          'itag': 22,
          'url': 'https://example.com/v-720.mp4',
          'mimeType': 'video/mp4; codecs="avc1.64001F"',
          'qualityLabel': '720p',
          'fps': 30,
          'bitrate': 2000000,
          'contentLength': '800',
        },
        {
          'itag': 140,
          'url': 'https://example.com/a-128.m4a',
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'audioQuality': 'AUDIO_QUALITY_MEDIUM',
          'bitrate': 128000,
          'contentLength': '200',
        },
      ],
      'serverAbrStreamingUrl': 'https://example.com/sabr',
    },
    'captions': {
      'playerCaptionsTracklistRenderer': {
        'captionTracks': [
          {
            'baseUrl': 'https://example.com/captions?lang=en',
            'languageCode': 'en',
            'name': {'simpleText': 'English'},
          },
        ],
      },
    },
    'microformat': {
      'playerMicroformatRenderer': {
        'publishDate': '2024-01-01',
        'description': {'simpleText': 'A description with a timestamp 1:23'},
        'thumbnail': {
          'thumbnails': [
            {'url': 'https://example.com/thumb.jpg'},
          ],
        },
      },
    },
    'storyboards': {
      'playerStoryboardSpecRenderer': {
        'spec':
            'https://i.ytimg.com/sb/TESTVIDEO01/storyboard3_L\$L/\$N.jpg?sqp=SIGH0|48'
                '#27#100#10#10#0#default'
                '#rs\$SIGH1|80#45#108#10#10#2000#M\$M'
                '#rs\$SIGH2|160#90#108#5#5#2000#M\$M',
      },
    },
  };

  static final searchResponse = {
    'contents': {
      'twoColumnSearchResultsRenderer': {
        'primaryContents': {
          'sectionListRenderer': {
            'contents': [
              {
                'itemSectionRenderer': {
                  'contents': [
                    {
                      'videoRenderer': {
                        'videoId': 'TESTVIDEO01',
                        'title': {
                          'runs': [
                            {'text': 'A Test Video'},
                          ],
                        },
                        'ownerText': {
                          'runs': [
                            {
                              'text': 'Test Channel',
                              'navigationEndpoint': {
                                'browseEndpoint': {
                                  'browseId': 'UCtestchannel0000000000',
                                },
                              },
                            },
                          ],
                        },
                        'lengthText': {'simpleText': '3:33'},
                        'viewCountText': {'simpleText': '12K views'},
                        'publishedTimeText': {'simpleText': '2 days ago'},
                        'thumbnail': {
                          'thumbnails': [
                            {'url': 'https://example.com/t1.jpg'},
                            {'url': 'https://example.com/t2.jpg'},
                          ],
                        },
                        // Present on every live videoRenderer. It was in the
                        // fixture-less real responses too — just never read.
                        'channelThumbnailSupportedRenderers': {
                          'channelThumbnailWithLinkRenderer': {
                            'thumbnail': {
                              'thumbnails': [
                                {
                                  'url': 'https://example.com/avatar-88.jpg',
                                  'width': 88,
                                  'height': 88,
                                },
                              ],
                            },
                          },
                        },
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
      },
    },
  };

  static final channelResponse = {
    'metadata': {
      'channelMetadataRenderer': {
        'title': 'Test Channel',
        'description': 'A channel for tests',
        'externalId': 'UCtestchannel0000000000',
      },
    },
    'header': {
      'pageHeaderViewModel': {
        'title': {
          'dynamicTextViewModel': {
            'text': {'content': 'Test Channel'},
          },
        },
        'metadata': {
          'contentMetadataViewModel': {
            'metadataRows': [
              {
                'metadataParts': [
                  {
                    'text': {'content': '@testchannel'},
                  },
                ],
              },
              {
                'metadataParts': [
                  {
                    'text': {'content': '12K subscribers'},
                  },
                  {
                    'text': {'content': '48 videos'},
                  },
                ],
              },
            ],
          },
        },
      },
    },
    'contents': {
      'twoColumnBrowseResultsRenderer': {
        'tabs': [
          {
            'tabRenderer': {
              'title': 'Videos',
              'selected': true,
              'endpoint': {
                'browseEndpoint': {
                  'browseId': 'UCtestchannel0000000000',
                  'params': 'EgZ2aWRlb3PyBgQKAjoA',
                },
              },
            },
          },
        ],
        'contents': [
          {
            'sectionListRenderer': {
              'contents': [
                {
                  'itemSectionRenderer': {
                    'contents': [
                      {
                        'lockupViewModel': {
                          'contentId': 'TESTVIDEO02',
                          'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
                          'contentImage': {
                            'thumbnailViewModel': {
                              'image': {
                                'sources': [
                                  {'url': 'https://example.com/l1.jpg'},
                                ],
                              },
                            },
                          },
                          'metadata': {
                            'lockupMetadataViewModel': {
                              'title': {'content': 'Lockup Video'},
                              'metadata': {
                                'contentMetadataViewModel': {
                                  'metadataRows': [
                                    {
                                      'metadataParts': [
                                        {
                                          'text': {'content': '1.2K views'},
                                        },
                                        {
                                          'text': {'content': '3 days ago'},
                                        },
                                      ],
                                    },
                                  ],
                                },
                              },
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            },
          },
        ],
      },
    },
  };

  static final nextResponse = {
    // The watched video's own channel: name, id and the real logo, in the same
    // response as the up-next shelf.
    'owner': {
      'videoOwnerRenderer': {
        'thumbnail': {
          'thumbnails': [
            {'url': 'https://example.com/owner-48.jpg', 'width': 48},
            {'url': 'https://example.com/owner-176.jpg', 'width': 176},
          ],
        },
        'title': {
          'runs': [
            {
              'text': 'Owner Channel',
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': 'UCownerchannel000000000'},
              },
            },
          ],
        },
      },
    },
    'contents': {
      'twoColumnWatchNextResults': {
        'secondaryResults': {
          'secondaryResults': {
            'results': [
              {
                'lockupViewModel': {
                  'contentId': 'TESTVIDEO03',
                  'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
                  'metadata': {
                    'lockupMetadataViewModel': {
                      'title': {'content': 'Related Video'},
                      'image': {
                        'decoratedAvatarViewModel': {
                          'avatar': {
                            'avatarViewModel': {
                              'image': {
                                'sources': [
                                  {
                                    'url':
                                        'https://example.com/related-avatar.jpg',
                                    'width': 68,
                                    'height': 68,
                                  },
                                ],
                              },
                            },
                          },
                          'rendererContext': {
                            'commandContext': {
                              'onTap': {
                                'innertubeCommand': {
                                  'browseEndpoint': {
                                    'browseId': 'UCotherchannel000000000',
                                  },
                                },
                              },
                            },
                          },
                        },
                      },
                      'metadata': {
                        'contentMetadataViewModel': {
                          'metadataRows': [
                            {
                              'metadataParts': [
                                {
                                  'text': {'content': 'Other Channel'},
                                },
                                {
                                  'text': {'content': '9K views'},
                                },
                              ],
                            },
                          ],
                        },
                      },
                    },
                  },
                },
              },
            ],
          },
        },
      },
    },
  };

  static final playlistResponse = {
    'metadata': {
      'playlistMetadataRenderer': {'title': 'A Test Playlist'},
    },
    'sidebar': {
      'playlistSidebarRenderer': {
        'items': [
          {
            'playlistSidebarPrimaryInfoRenderer': {
              'title': {
                'runs': [
                  {'text': 'A Test Playlist'},
                ],
              },
              'stats': [
                {'simpleText': '3 videos'},
                {'simpleText': '9,000 views'},
                {'simpleText': 'Updated today'},
              ],
              'description': {'simpleText': 'Playlist description'},
            },
          },
          {
            'playlistSidebarSecondaryInfoRenderer': {
              'videoOwner': {
                'videoOwnerRenderer': {
                  'title': {
                    'runs': [
                      {
                        'text': 'Test Channel',
                        'navigationEndpoint': {
                          'browseEndpoint': {
                            'browseId': 'UCtestchannel0000000000',
                          },
                        },
                      },
                    ],
                  },
                },
              },
            },
          },
        ],
      },
    },
    'contents': {
      'twoColumnBrowseResultsRenderer': {
        'secondaryContents': {
          'sectionListRenderer': {
            'contents': [
              {
                'itemSectionRenderer': {
                  'contents': [
                    {
                      'playlistVideoRenderer': {
                        'videoId': 'PLAYLISTVID1',
                        'title': {
                          'runs': [
                            {'text': 'First In Playlist'},
                          ],
                        },
                        'lengthText': {'simpleText': '4:20'},
                        'videoInfo': {
                          'runs': [
                            {'text': '9 views'},
                          ],
                        },
                      },
                    },
                    {
                      'playlistVideoRenderer': {
                        'videoId': 'PLAYLISTVID2',
                        'title': {
                          'runs': [
                            {'text': 'Second In Playlist'},
                          ],
                        },
                        'lengthText': {'simpleText': '1:00'},
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
      },
    },
  };

  static const rss = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/">
 <entry>
  <id>yt:video:RSSVIDEO001</id>
  <yt:videoId>RSSVIDEO001</yt:videoId>
  <title>Fresh From RSS</title>
  <published>2026-11-26T10:00:00+00:00</published>
  <author><name>Test Channel</name></author>
  <media:group>
   <media:thumbnail url="https://example.com/rss.jpg" width="168" height="94"/>
   <media:community><media:statistics views="4200"/></media:community>
  </media:group>
 </entry>
</feed>''';
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/agent_tool.dart';

typedef HttpGetText = Future<String?> Function(Uri uri);

/// Free, zero-API-key client-side Web Search tool compatible with Gemini Free Tier.
///
/// Queries free public endpoints in parallel with strict timeouts:
/// 1. DuckDuckGo Instant Answer JSON API (fast structured facts & summaries)
/// 2. DuckDuckGo HTML Lite (broad live web snippets for current events/news)
/// 3. Wikipedia Search API (authoritative factual fallback)
class WebSearchTool extends AgentTool {
  WebSearchTool({HttpGetText? httpGet}) : _httpGet = httpGet ?? _defaultHttpGet;

  final HttpGetText _httpGet;

  static const Duration _requestTimeout = Duration(seconds: 5);
  static const String _userAgent = 'VeloraApp/1.0 (Android Voice Assistant)';

  @override
  String get name => 'web_search';

  @override
  String get displayName => 'Web Search';

  @override
  String get category => 'search';

  @override
  String get description =>
      'Searches the web using free public sources for live information, facts, definitions, news, weather, or general knowledge. '
      'Summarize findings naturally in spoken language without reading raw URLs aloud.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  Duration get timeout => const Duration(seconds: 8);

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'query': ToolParamSpec(
          type: 'string',
          required: true,
          description:
              'Concise search query, e.g. "current weather in Islamabad" or "latest cricket score".',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final query = (invocation.args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return ToolResult.error(
        errorCode: 'INVALID_QUERY',
        retryable: true,
        message: 'Search query cannot be empty.',
      );
    }

    if (context.cancellationToken.isCancelled) {
      return ToolResult.error(
        errorCode: 'CANCELLED',
        message: 'Search was cancelled.',
      );
    }

    // Run free public sources concurrently so one slow endpoint never blocks the call.
    final providerOutcomes = await Future.wait<_ProviderFetchOutcome>([
      _fetchDuckDuckGoInstant(query),
      _fetchDuckDuckGoHtml(query),
      _fetchWikipedia(query),
    ]);

    if (context.cancellationToken.isCancelled) {
      return ToolResult.error(
        errorCode: 'CANCELLED',
        message: 'Search was cancelled.',
      );
    }

    final anyProviderReachable = providerOutcomes.any((o) => o.reachable);
    final merged = <_SearchSnippet>[];
    final seenKeys = <String>{};
    for (final outcome in providerOutcomes) {
      for (final item in outcome.snippets) {
        final key = item.snippet.toLowerCase().trim();
        if (key.isEmpty || seenKeys.contains(key)) continue;
        seenKeys.add(key);
        merged.add(item);
        if (merged.length >= 5) break;
      }
      if (merged.length >= 5) break;
    }

    if (merged.isEmpty) {
      if (!anyProviderReachable) {
        return ToolResult.error(
          errorCode: 'SEARCH_UNAVAILABLE',
          retryable: true,
          message:
              'Live web search providers are currently unreachable for "$query".',
          hint:
              'Do not keep retrying. Answer from your general knowledge if appropriate, or briefly let the user know live web search is temporarily unavailable.',
          uiCardTitle: 'Web search unavailable',
          uiCardSubtitle: 'Providers unreachable',
        );
      }
      return ToolResult.error(
        errorCode: 'NO_RESULTS',
        retryable: false,
        message: 'No live web results were returned for "$query".',
        hint:
            'Either rephrase once with shorter keywords or answer directly from general knowledge without retrying repeatedly.',
        uiCardTitle: 'Web search',
        uiCardSubtitle: 'No results for "$query"',
      );
    }

    final resultMaps = [
      for (final r in merged)
        {
          'title': r.title,
          'snippet': r.snippet,
          'source': r.source,
          if (r.url.isNotEmpty) 'url': r.url,
        },
    ];

    return ToolResult.success(
      data: {
        'query': query,
        'count': resultMaps.length,
        'results': resultMaps,
      },
      userMessage: 'Found ${resultMaps.length} web result(s) for "$query".',
      uiCardTitle: 'Searched "$query"',
      uiCardSubtitle: '${resultMaps.length} result(s) found',
    );
  }

  Future<_ProviderFetchOutcome> _fetchDuckDuckGoInstant(String query) async {
    final uri = Uri.https('api.duckduckgo.com', '/', {
      'q': query,
      'format': 'json',
      'no_html': '1',
      'skip_disambig': '1',
    });
    final body = await _safeGet(uri);
    if (body == null) return const _ProviderFetchOutcome.unreachable();
    if (body.trim().isEmpty) return const _ProviderFetchOutcome.empty();

    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return const _ProviderFetchOutcome.empty();
      }
      final out = <_SearchSnippet>[];

      final answer = (decoded['Answer'] as String?)?.trim() ?? '';
      if (answer.isNotEmpty) {
        out.add(_SearchSnippet(
          title: (decoded['Heading'] as String?)?.trim().isNotEmpty == true
              ? (decoded['Heading'] as String).trim()
              : query,
          snippet: _cleanText(answer),
          url: (decoded['AbstractURL'] as String?)?.trim() ?? '',
          source: 'DuckDuckGo Instant Answer',
        ));
      }

      final abstractText = (decoded['AbstractText'] as String?)?.trim() ?? '';
      if (abstractText.isNotEmpty) {
        out.add(_SearchSnippet(
          title: (decoded['Heading'] as String?)?.trim().isNotEmpty == true
              ? (decoded['Heading'] as String).trim()
              : query,
          snippet: _cleanText(abstractText),
          url: (decoded['AbstractURL'] as String?)?.trim() ?? '',
          source:
              (decoded['AbstractSource'] as String?)?.trim().isNotEmpty == true
                  ? (decoded['AbstractSource'] as String).trim()
                  : 'DuckDuckGo',
        ));
      }

      final related = decoded['RelatedTopics'];
      if (related is List) {
        for (final entry in related) {
          if (out.length >= 3) break;
          if (entry is Map<String, dynamic>) {
            final text = (entry['Text'] as String?)?.trim() ?? '';
            final url = (entry['FirstURL'] as String?)?.trim() ?? '';
            if (text.isNotEmpty) {
              out.add(_SearchSnippet(
                title: query,
                snippet: _cleanText(text),
                url: url,
                source: 'DuckDuckGo',
              ));
            }
          }
        }
      }
      return _ProviderFetchOutcome(reachable: true, snippets: out);
    } catch (_) {
      return const _ProviderFetchOutcome.empty();
    }
  }

  Future<_ProviderFetchOutcome> _fetchDuckDuckGoHtml(String query) async {
    final uri = Uri.https('html.duckduckgo.com', '/html/', {'q': query});
    final body = await _safeGet(uri);
    if (body == null) return const _ProviderFetchOutcome.unreachable();
    if (body.trim().isEmpty) return const _ProviderFetchOutcome.empty();

    try {
      final out = <_SearchSnippet>[];
      final titleMatches = RegExp(
        r'<a[^>]*class="result__a"[^>]*href="([^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).allMatches(body).toList();
      final snippetMatches = RegExp(
        r'class="result__snippet"[^>]*>(.*?)</(?:a|div|span)>',
        dotAll: true,
      ).allMatches(body).toList();

      final count = titleMatches.length < snippetMatches.length
          ? titleMatches.length
          : snippetMatches.length;

      for (var i = 0; i < count && out.length < 4; i++) {
        final rawUrl = titleMatches[i].group(1) ?? '';
        final title = _cleanText(titleMatches[i].group(2) ?? '');
        final snippet = _cleanText(snippetMatches[i].group(1) ?? '');
        if (title.isEmpty || snippet.isEmpty) continue;
        out.add(_SearchSnippet(
          title: title,
          snippet: snippet,
          url: _unwrapDuckDuckGoUrl(rawUrl),
          source: 'Web',
        ));
      }
      return _ProviderFetchOutcome(reachable: true, snippets: out);
    } catch (_) {
      return const _ProviderFetchOutcome.empty();
    }
  }

  Future<_ProviderFetchOutcome> _fetchWikipedia(String query) async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'srlimit': '2',
      'utf8': '1',
      'format': 'json',
    });
    final body = await _safeGet(uri);
    if (body == null) return const _ProviderFetchOutcome.unreachable();
    if (body.trim().isEmpty) return const _ProviderFetchOutcome.empty();

    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return const _ProviderFetchOutcome.empty();
      }
      final queryObj = decoded['query'];
      if (queryObj is! Map<String, dynamic>) {
        return const _ProviderFetchOutcome.empty();
      }
      final results = queryObj['search'];
      if (results is! List) return const _ProviderFetchOutcome.empty();

      final out = <_SearchSnippet>[];
      for (final item in results) {
        if (item is! Map<String, dynamic>) continue;
        final title = (item['title'] as String?)?.trim() ?? '';
        final snippet = _cleanText((item['snippet'] as String?) ?? '');
        if (title.isEmpty || snippet.isEmpty) continue;
        final slug = Uri.encodeComponent(title.replaceAll(' ', '_'));
        out.add(_SearchSnippet(
          title: title,
          snippet: snippet,
          url: 'https://en.wikipedia.org/wiki/$slug',
          source: 'Wikipedia',
        ));
      }
      return _ProviderFetchOutcome(reachable: true, snippets: out);
    } catch (_) {
      return const _ProviderFetchOutcome.empty();
    }
  }

  Future<String?> _safeGet(Uri uri) async {
    try {
      return await _httpGet(uri).timeout(_requestTimeout);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _defaultHttpGet(Uri uri) async {
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client.getUrl(uri).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/json,text/html',
      );
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        return null;
      }
      return await utf8.decoder.bind(response).join().timeout(_requestTimeout);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String _unwrapDuckDuckGoUrl(String raw) {
    final cleaned = _decodeHtmlEntities(raw).trim();
    if (cleaned.startsWith('//')) {
      final parsed = Uri.tryParse('https:$cleaned');
      final uddg = parsed?.queryParameters['uddg'];
      if (uddg != null && uddg.isNotEmpty) return uddg;
      return 'https:$cleaned';
    }
    return cleaned;
  }

  static String _cleanText(String raw) {
    final noTags = raw.replaceAll(RegExp(r'<[^>]*>'), ' ');
    return _decodeHtmlEntities(noTags)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
  }
}

class _ProviderFetchOutcome {
  final bool reachable;
  final List<_SearchSnippet> snippets;

  const _ProviderFetchOutcome({
    required this.reachable,
    required this.snippets,
  });

  const _ProviderFetchOutcome.unreachable()
      : reachable = false,
        snippets = const [];

  const _ProviderFetchOutcome.empty()
      : reachable = true,
        snippets = const [];
}

class _SearchSnippet {
  final String title;
  final String snippet;
  final String url;
  final String source;

  const _SearchSnippet({
    required this.title,
    required this.snippet,
    required this.url,
    required this.source,
  });
}

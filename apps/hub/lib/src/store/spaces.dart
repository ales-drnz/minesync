part of '../store.dart';

/// Spaces: summaries, creation, changes, deletion.
extension StoreSpaces on HubStore {
  SpaceSummary _summary(SpaceState st) {
    var s = SpaceSummary(
      id: st.id,
      name: st.meta.name,
      profile: st.meta.profile,
      createdAt: st.meta.createdAt,
      head: st.headSummary,
      lock: st.lock == null ? null : _holder(st, st.lock!),
      dnsName: dns.nameOf(st.id),
      world: worldChipOf?.call(st.id, st.headDigest),
      worldPending: worldPendingOf?.call(st.id, st.headDigest) ?? false,
      lastSession: lastSessionOf?.call(st.id),
    );
    for (final d in summaryDecorators.toList()) {
      try {
        s = d(s);
      } catch (e, stack) {
        _log('hub: ${st.id}: summary: $e\n$stack');
      }
    }
    return s;
  }

  SpaceDetails _details(SpaceState st) {
    final prof = settings.exclusionsOf(st.meta.profile);
    return SpaceDetails(
      _summary(st),
      exclusions: [...prof, ...st.meta.exclusions],
      ownExclusions: st.meta.exclusions,
      profileExclusions: prof,
      settings: effectiveSettings(st).spaceSettings,
      inherited: settings.spaceSettings,
      overrides: st.meta.overrides,
      usage: _usage?.spaces[st.id],
    );
  }

  List<SpaceSummary> listSpaces() {
    final out = [for (final s in _spaces.values) _summary(s)];
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Map<String, Object?> details(String id) => _details(_space(id)).toJson();

  /// Summary of a space (for whoever adds endpoints).
  SpaceSummary summary(String id) => _summary(_space(id));

  /// Ids of the spaces present.
  Iterable<String> get spaceIds => _spaces.keys;

  /// Id of a space from its name: lowercase, digits and dashes; unique.
  String slugFor(String name) {
    var s = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
    s = s.replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.length > 48) s = s.substring(0, 48).replaceAll(RegExp(r'-+$'), '');
    if (s.isEmpty) s = 'space';
    // a Windows device name (con, aux, ...) is not a valid folder
    if (checkPath(s) != null) s = 'space-$s';
    var id = s;
    for (var i = 2; _spaces.containsKey(id) || _gone.contains(id); i++) {
      id = '$s-$i';
    }
    return id;
  }

  Future<Map<String, Object?>> createSpace(
    Identity who, {
    required String name,
    required Profile profile,
    List<String> exclusions = const [],
  }) async {
    final n = validateSpaceName(name);
    final ex = validateExclusions(exclusions);
    final id = slugFor(n);
    final dir = '$spacesDir/$id';
    final meta = SpaceMeta(
      id: id,
      name: n,
      profile: profile,
      createdAt: clock.wallMs(),
      exclusions: ex,
    );
    final st = SpaceState(meta, dir);
    _spaces[id] = st; // reserves the id right away
    final existed = await Directory(dir).exists();
    try {
      await Directory(st.generationsDir).create(recursive: true);
      await writeJsonAtomic('$dir/space.json', meta.toJson());
      await _writeHead(st);
      await fsyncDir(spacesDir);
    } catch (_) {
      _spaces.remove(id);
      // without space.json the folder does not become a space on restart; a
      // folder that was already there (not loaded) is left as it is
      try {
        if (existed) {
          await File('$dir/space.json').delete();
        } else {
          await Directory(dir).delete(recursive: true);
        }
      } on FileSystemException catch (e) {
        _log('hub: $id: creation cancelled, cleanup failed: $e');
      }
      rethrow;
    }
    events.publish(EventType.spaceCreate, space: id, actor: who.name, data: {'name': n});
    return _details(st).toJson();
  }

  /// Name, own exclusions and overrides of a space. The overrides also
  /// update «Last change: …» (section `spaces`).
  Future<Map<String, Object?>> patchSpace(Identity who, String id, Map<String, Object?> body) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      String? name;
      List<String>? ex;
      Map<String, Object?>? ov;
      for (final k in body.keys) {
        if (k != 'name' && k != 'exclusions' && k != 'overrides') {
          throw ApiError(ErrorCode.badRequest, 'unknown field $k', details: {'field': k});
        }
      }
      if (body.containsKey('name')) {
        final v = body['name'];
        if (v is! String) {
          throw const ApiError(
            ErrorCode.badRequest,
            'name: expected a string',
            details: {'field': 'name'},
          );
        }
        name = validateSpaceName(v);
      }
      if (body.containsKey('exclusions')) {
        final v = body['exclusions'];
        if (v is! List<Object?> || v.any((e) => e is! String)) {
          throw const ApiError(
            ErrorCode.badRequest,
            'exclusions: expected a list of strings',
            details: {'field': 'exclusions'},
          );
        }
        ex = validateExclusions(v.cast<String>());
      }
      if (body.containsKey('overrides')) ov = mergeOverrides(st.meta.overrides, body['overrides']);
      final meta = st.meta.copyWith(name: name, exclusions: ex, overrides: ov);
      await writeJsonAtomic('${st.dir}/space.json', meta.toJson());
      st.meta = meta;
      events.publish(
        EventType.spaceUpdate,
        space: id,
        actor: who.name,
        data: {'fields': body.keys.toList()},
      );
      if (ov != null) {
        await _settingsIo.run(() async {
          final c = _change(who, 'spaces');
          await _saveSettings(settings, c);
          settingsChanged = c;
        });
      }
      return _details(st).toJson();
    });
  }

  Future<void> deleteSpace(Identity who, String id) {
    final st = _space(id);
    return st.mutex.run(() async {
      _space(id);
      final l = st.lock;
      if (l != null && !l.isStale(clock, options.lockTtl)) throw _lockedBy(st, l);
      _sweepNeeded = true;
      final trash = '$spacesDir/.deleted-$id-${_randomId(4)}';
      await Directory(st.dir).rename(trash);
      // Point of no return: the space is gone from disk, and a restart
      // finishes deleting any .deleted-* folder. Memory follows at once,
      // and the cleanup below is best effort: an error there must not
      // answer 500 for a deletion that happened, nor skip the event.
      st
        ..deleted = true
        ..lock = null;
      _spaces.remove(id);
      _gone.add(id);
      try {
        await fsyncDir(spacesDir);
      } catch (e) {
        _log('hub: deleting space $id: fsync of spaces/ failed: $e');
      }
      await _saveGone();
      for (final p in _pushes.values.where((p) => p.space == id).toList()) {
        await _dropPush(p, expired: false);
      }
      try {
        await Directory(trash).delete(recursive: true);
      } catch (e) {
        _log('hub: deleting space $id: $trash left behind, removed at the next start: $e');
      }
      events.publish(EventType.spaceDelete, space: id, actor: who.name);
      scheduleMaintenance();
    });
  }

  /// Writes the ids of the deleted spaces. An error does not undo the
  /// deletion: after a restart the space would answer `not_found`.
  Future<void> _saveGone() => _goneIo.run(() async {
    try {
      await writeJsonAtomic(gonePath, _gone.toList()..sort());
    } catch (e) {
      _log('hub: gone.json not written: $e');
    }
  });

  /// `POST /exclusions/test`: [path] against the exclusions of a space, of a
  /// profile or of an unsaved list ([patterns]).
  ExclusionTest testExclusions({
    required String path,
    String? spaceId,
    Profile? profile,
    List<String>? patterns,
  }) {
    if (utf8.encode(path).length > maxPathBytes) {
      throw const ApiError(
        ErrorCode.badRequest,
        'path: at most 1024 bytes',
        details: {'field': 'path'},
      );
    }
    List<String> prof = const [];
    List<String> own = const [];
    if (patterns != null) {
      own = patterns;
    } else if (spaceId != null) {
      final st = _space(spaceId);
      prof = settings.exclusionsOf(st.meta.profile);
      own = st.meta.exclusions;
    } else {
      prof = settings.exclusionsOf(profile ?? Profile.minecraft);
    }
    final hit = Exclusions([...prof, ...own]).firstMatch(path);
    if (hit == null) return ExclusionTest(path: path, excluded: false);
    final ExclusionSource src;
    if (systemExclusions.contains(hit)) {
      src = ExclusionSource.system;
    } else if (patterns != null) {
      src = ExclusionSource.draft;
    } else if (prof.any((p) => p.trim() == hit)) {
      src = ExclusionSource.profile;
    } else {
      src = ExclusionSource.space;
    }
    return ExclusionTest(path: path, excluded: true, pattern: hit, source: src);
  }
}

/// Name of a space: 1–64 characters, without control characters.
String validateSpaceName(String name) {
  final n = name.trim();
  if (n.isEmpty || n.length > 64) {
    throw const ApiError(
      ErrorCode.badRequest,
      'name: must be 1 to 64 characters',
      details: {'field': 'name'},
    );
  }
  if (n.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
    throw const ApiError(
      ErrorCode.badRequest,
      'name: control characters are not allowed',
      details: {'field': 'name'},
    );
  }
  return n;
}

/// Own exclusions: at most 500 lines of at most 256 characters.
List<String> validateExclusions(List<String> ex) {
  if (ex.length > 500) {
    throw const ApiError(
      ErrorCode.badRequest,
      'exclusions: at most 500',
      details: {'field': 'exclusions'},
    );
  }
  final out = <String>[];
  for (final e in ex) {
    if (e.length > 256 || e.contains('\n') || e.contains('\r') || e.contains('\x00')) {
      throw ApiError(
        ErrorCode.badRequest,
        'exclusions: invalid pattern',
        details: {'field': 'exclusions', 'pattern': e},
      );
    }
    final t = e.trim();
    if (t.isNotEmpty) out.add(t);
  }
  return out;
}

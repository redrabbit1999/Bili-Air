part of 'feed_refresher.dart';

// 刷新执行与单作者拉取逻辑，负责批次并发、风控中断、快照写盘与结果归类。
extension _FeedRefresherRunner on FeedRefresher {
  // 执行一次刷新：后台按共享节流槽位最多 2 并发（风控期自动退回单并发），手动按间隔并发，共用快照合并写盘与作者拉取。
  Future<void> _runRefresh(
    Subscriptions store,
    AuthorService service, {
    required bool manual,
    bool force = false,
  }) async {
    var snapshot = FeedCache(videos: {}, updatedAt: {}),
        pending = const <Author>[];
    var unsaved = <int>{},
        savingIds = <int>{},
        storageFailed = false,
        cycleStarted = false,
        finalPublished = false,
        riskNoted = false,
        riskFailed = false,
        anySuccess = false,
        moreDue = false;
    void publish(bool loading) => _publish(
      store,
      snapshot,
      loading: loading,
      completed: _completed,
      total: _total,
      storageFailed: storageFailed,
    );
    void progress() {
      _completed++;
      publish(_completed < _total);
    }

    final saver = _SnapshotSaver(
      () async {
        savingIds = unsaved.toSet();
        await store.saveFeedSnapshot(snapshot);
        unsaved.removeAll(savingIds);
      },
      (error) {
        AppError.from(error).log('保存订阅缓存');
        storageFailed = true;
        if (!manual) {
          final retryAt = DateTime.now().add(const Duration(seconds: 30));
          for (final id in savingIds) {
            _retryAfter[id] = retryAt;
          }
        }
        if (!_disposed) publish(manual ? false : _completed < _total);
      },
    );
    try {
      await store.load();
      if (manual ? _disposed : _stopped) return;
      snapshot = await store.loadFeedSnapshot();
      if (_disposed) return;
      _pruneRetries(store.contains);
      bool prune(Map<int, Object?> m) {
        final n = m.length;
        m.removeWhere((id, _) => !store.contains(id));
        return m.length != n;
      }

      final removed =
          prune(snapshot.videos) |
          prune(snapshot.updatedAt) |
          prune(snapshot.authorUpdatedAt);
      if (!manual && removed) {
        try {
          await store.saveFeedSnapshot(snapshot);
        } catch (error) {
          AppError.from(error).log('保存订阅缓存');
          storageFailed = true;
        }
      }
      final now = DateTime.now();
      if (!manual) {
        if (_isPausedAt(now)) return;
        final due = _dueAuthors(store.authors, snapshot, now);
        if (due.isEmpty) {
          if (removed || storageFailed) {
            publish(false);
            finalPublished = true;
          }
          return;
        }
        // 单轮最多刷新一批到期作者，余下的留到歇息后继续，避免一次性密集请求。
        pending = due.length > FeedRefresher._maxBatch
            ? due.sublist(0, FeedRefresher._maxBatch)
            : due;
        moreDue = due.length > pending.length;
      } else {
        pending = [
          for (final a in store.authors)
            if (_manualDue(a, snapshot, now, force)) a,
        ]..sort((a, b) => compareAuthorUpdatedAt(snapshot, a, b));
        if (removed) saver.markDirty();
      }
      _total = pending.length;
      _completed = 0;
      cycleStarted = true;
      publish(manual ? pending.isNotEmpty : true);
      var nextIndex = 0;
      final workers = manual
          ? math.min(pending.length, FeedRefresher._maxConcurrency)
          : math.min(
              pending.length,
              _riskLevel > 0 ? 1 : FeedRefresher._backgroundConcurrency,
            );
      await Future.wait([
        for (var i = 0; i < workers; i++)
          () async {
            while (nextIndex < pending.length &&
                (manual ? !_disposed : !_stopped)) {
              final author = pending[nextIndex++],
                  authorNow = DateTime.now(),
                  id = author.id;
              if (!store.contains(id)) {
                if (manual) progress();
                continue;
              }
              // 手动刷新触发风控后立即停止继续拉取本轮剩余作者，避免并发请求放大风控。
              if (manual) {
                if (riskFailed) break;
                await _takeTurn();
                if (_disposed) return;
                if (riskFailed) break;
                if (!store.contains(id)) {
                  progress();
                  continue;
                }
              } else if (_isPausedAt(authorNow)) {
                await saver.flush();
                break;
              }
              final result = await _refreshAuthor(
                store,
                service,
                snapshot,
                author,
                saver,
                manual: manual,
                force: force,
                now: authorNow,
                unsaved: unsaved,
              );
              if (manual) {
                if (_disposed) return;
                if (result == _Result.ok) {
                  anySuccess = true;
                } else if (result == _Result.risk) {
                  riskFailed = true;
                  if (!riskNoted) {
                    riskNoted = true;
                    _noteRiskControl(DateTime.now());
                  }
                }
              } else if (result == _Result.skip) {
                await saver.flush();
                break;
              }
              progress();
              if (!manual && (_completed >= _total || _stopped)) {
                await saver.flush();
              }
            }
          }(),
      ]);
      if (manual) {
        if (_disposed) return;
        await saver.flush();
        if (_disposed) return;
        if (!riskFailed && anySuccess) {
          _riskLevel = 0;
          _successStreak = 0;
          _pausedUntil = null;
        }
      } else if (_completed >= _total) {
        finalPublished = true;
        _batchRestPending = moreDue && !_stopped;
      }
    } catch (error) {
      if (_disposed) return;
      AppError.from(error).log(manual ? '读取订阅缓存' : '刷新订阅');
      if (manual) {
        _publish(store, snapshot, loading: false, storageFailed: storageFailed);
      }
    } finally {
      if (manual) {
        saver.dispose();
      } else {
        await saver.flush();
        saver.dispose();
      }
      _total = 0;
      _completed = 0;
      if (!manual && cycleStarted && !finalPublished && !_stopped) {
        try {
          publish(false);
        } catch (error) {
          AppError.from(error).log('读取订阅缓存');
        }
      }
    }
  }

  // 拉取单个作者资料与视频并写回快照；手动与后台共用，差异由 [manual]、[force] 控制。
  Future<_Result> _refreshAuthor(
    Subscriptions store,
    AuthorService service,
    FeedCache snapshot,
    Author author,
    _SnapshotSaver saver, {
    required bool manual,
    bool force = false,
    DateTime? now,
    Set<int>? unsaved,
  }) async {
    final id = author.id;
    var metadataChanged = false;
    bool bgActive() => !_disposed && _manual == null;
    bool alive() => !_disposed && store.contains(id);
    Future<bool> saveMetadata(Author current, bool checkDisposed) async {
      await store.updateAuthor(current);
      if (!store.contains(id) || (checkDisposed && _disposed)) return false;
      snapshot.authorUpdatedAt[id] = DateTime.now();
      return true;
    }

    try {
      final metaNow = manual ? DateTime.now() : now!,
          metaAt = snapshot.authorUpdatedAt[id];
      final metadataDue =
          metaAt == null ||
          metaAt.isAfter(metaNow) ||
          metaNow.difference(metaAt) >= FeedRefresher._metadataPeriod ||
          author.avatar.isEmpty;
      var current = author;
      if (metadataDue) {
        if (!manual) {
          await _pace();
          if (!bgActive()) return _Result.skip;
        }
        current = await service.fetchAuthor(id, gentle: !manual);
        if (!alive()) return _Result.skip;
        if (!manual) {
          if (!await saveMetadata(current, false)) return _Result.skip;
          metadataChanged = true;
        }
      }
      if (!manual) {
        await _pace();
        if (!bgActive() || !store.contains(id)) return _Result.skip;
      }
      final videos = manual
          ? await service.fetchVideos(current)
          : await service.fetchVideos(current, gentle: true);
      if (!alive() ||
          (manual && metadataDue && !await saveMetadata(current, true))) {
        return _Result.skip;
      }
      final previous = latestVideos([author], snapshot.videos),
          latest = latestVideos([author], {id: videos});
      final previousId = previous.isEmpty ? null : previous.single.bvid,
          latestId = latest.isEmpty ? null : latest.single.bvid;
      if (previousId != latestId) {
        if (previousId != null) _newVideoIds.remove(previousId);
        if (latestId != null && (manual ? force : previousId != null)) {
          _newVideoIds.add(latestId);
          if (!_followingTabVisible) _hasUnseenUpdate = true;
        }
      }
      snapshot.videos[id] = latest;
      snapshot.updatedAt[id] = DateTime.now();
      _failures.remove(id);
      _retryAfter.remove(id);
      if (!manual) {
        _noteSuccess();
        unsaved?.add(id);
      }
      saver.markDirty();
      return _Result.ok;
    } catch (error) {
      if (_disposed) return _Result.skip;
      final appError = AppError.from(error)..log('刷新订阅'),
          tracked = manual || store.contains(id),
          risk = appError.kind == AppErrorKind.riskControl;
      if (tracked) _failRetry(id, DateTime.now());
      if (risk && !manual && tracked) _noteRiskControl(DateTime.now());
      if (!manual && metadataChanged) {
        unsaved?.add(id);
        saver.markDirty();
      }
      return risk ? _Result.risk : _Result.fail;
    }
  }
}

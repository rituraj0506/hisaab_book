import 'package:flutter/material.dart';

import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';

/// Loads [load] and shows [builder]: a skeleton first, an error with Try again,
/// pull down to load again. If a reload fails, the old numbers stay on screen and
/// a message says so. [StaffLoaderState.reload] loads again from outside.
class StaffLoader<T> extends StatefulWidget {
  const StaffLoader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;

  /// Must return something that scrolls, for pull-down.
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<StaffLoader<T>> createState() => StaffLoaderState<T>();
}

class StaffLoaderState<T> extends State<StaffLoader<T>> {
  T? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_data == null) {
        setState(() => _error = e.toString());
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) {
      return RefreshIndicator(
        onRefresh: reload,
        child: widget.builder(context, data),
      );
    }
    if (_error == null) return const BorrowersSkeleton();
    return BorrowersErrorState(message: _error, onRetry: reload);
  }
}

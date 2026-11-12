/// What Home shows.
library;

import 'package:tickify_core/tickify_core.dart';

/// Whether Home welcomes instead: a workspace you can write that has no issue yet.
bool showsWelcome(Workspace ws) => ws.info.writable && ws.issues.isEmpty;

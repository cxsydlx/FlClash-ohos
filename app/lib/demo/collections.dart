import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';

class MemoryScripts extends Scripts {
  final List<Script> initial;

  MemoryScripts([this.initial = const []]);

  @override
  Stream<List<Script>> build() => Stream.value(initial);
}

class MemoryGlobalRules extends GlobalRules {
  final List<Rule> initial;

  MemoryGlobalRules([this.initial = const []]);

  @override
  Stream<List<Rule>> build() => Stream.value(initial);
}

class MemoryIconSets extends IconSets {
  final List<IconSet> initial;

  MemoryIconSets([this.initial = const []]);

  @override
  Stream<List<IconSet>> build() => Stream.value(initial);
}

class MemoryClashProviders extends ClashProviders {
  final List<ClashProvider> initial;

  MemoryClashProviders([this.initial = const []]);

  @override
  Stream<List<ClashProvider>> build() => Stream.value(initial);
}

class MemoryMitmModules extends MitmModules {
  final List<MitmModule> initial;

  MemoryMitmModules([this.initial = const []]);

  @override
  Stream<List<MitmModule>> build() => Stream.value(initial);
}

bool get webRestVisible => true;

class WebRestLifecycle {
  WebRestLifecycle(void Function() onVisible);
  void dispose() {}
}

Future<bool> playWebRestSound() async => false;

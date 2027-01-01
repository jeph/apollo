/// What decides how much may move on the screen. `isScreenOff` is also true
/// while a screen saver runs.
typedef ComputerState = ({
  bool savesPower,
  bool reducesMotion,
  bool isLocked,
  bool isScreenOff,
});

abstract interface class ComputerStateSource() {
  Future<ComputerState> state();

  Stream<ComputerState> get changes;
}

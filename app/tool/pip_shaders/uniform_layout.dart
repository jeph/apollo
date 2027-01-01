import 'agsl_source.dart';

/// Where a uniform goes in the array that all of them are packed into. It has
/// `count` groups of `size` floats, which start [UniformLayout.vector] apart.
typedef UniformPlace = ({int offset, int size, int count, bool isArray});

/// Packs all uniforms into one array of vectors, because Metal doesn't allow
/// more than 31 separate ones.
class UniformLayout {
  new of(Iterable<AgslSource> sources) {
    for (final source in sources) {
      for (final uniform in source.uniforms) {
        final name = uniform.name.text;
        if (places.containsKey(name)) {
          source.fail(
            uniform.name,
            "uniform '$name' is declared twice, so move it to a file that "
            'all of these shaders share',
          );
        }
        places[name] = _place(source, uniform);
      }
    }
  }

  /// The floats in a vector.
  static const vector = 4;

  static const _sizes = {'float': 1, 'float2': 2, 'float3': 3, 'float4': 4};

  final places = <String, UniformPlace>{};

  /// How much of each vector is in use.
  final _used = <int>[];

  int get vectors => _used.length;

  UniformPlace _place(AgslSource source, UniformDeclaration uniform) {
    final UniformDeclaration(:type, :count) = uniform;
    if (type.text == 'float3x3' && count == null) {
      return _newVectors(3, size: 3, isArray: false);
    }
    final size = _sizes[type.text];
    if (size == null || (count != null && size != vector)) {
      final kind = count == null ? 'a uniform' : 'an array';
      source.fail(type, "$kind of type '${type.text}' isn't supported");
    }
    if (count != null) return _newVectors(count, size: size, isArray: true);
    final room = _used.indexWhere((used) => used + size <= vector);
    if (room < 0) return _newVectors(1, size: size, isArray: false);
    final offset = room * vector + _used[room];
    _used[room] += size;
    return (offset: offset, size: size, count: 1, isArray: false);
  }

  UniformPlace _newVectors(
    int count, {
    required int size,
    required bool isArray,
  }) {
    final offset = vectors * vector;
    _used.addAll(List.filled(count, size));
    return (offset: offset, size: size, count: count, isArray: isArray);
  }
}

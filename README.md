# serialize.dart

![serialize.dart logo with a packed row of colored blocks](images/serialize.png)

A bitpacking serialization library for **Dart**. Part of the serialize
family, wire compatible with the
[C++](https://github.com/mas-bandwidth/serialize),
[C](https://github.com/mas-bandwidth/serialize.c),
[Go](https://github.com/mas-bandwidth/serialize.go),
[C#](https://github.com/mas-bandwidth/serialize.cs),
[Rust](https://github.com/mas-bandwidth/serialize.rs),
[JavaScript](https://github.com/mas-bandwidth/serialize.js),
[Java](https://github.com/mas-bandwidth/serialize.java) and
[Elixir](https://github.com/mas-bandwidth/serialize.elixir) libraries —
the same values produce the same bytes in every implementation, so a
stream written by one reads in any other.
[STANDARD.md](STANDARD.md) is the authority on every byte. The copy here
is vendored verbatim from
[mas-bandwidth/serialize](https://github.com/mas-bandwidth/serialize), along
with the shared conformance corpus in [conformance/](conformance) and its
negative controls in [conformance-controls/](conformance-controls); CI fails
if any of them drifts from upstream.

**Format version 2.1.** The wire carries only integers and bytes, and every
value has exactly one encoding: floats are finite, a packet ends at its
`end`, and every refusal names its rule. Every finite value 1.1 carried keeps
its exact bytes; `wstring` is gone. Release 2.2.0 is the first to carry 2.1;
releases 2.0.0 to 2.1.2 carry format 2.0. The two differ in
`serializeIntRelative` alone, whose fields they misread, so both ends of a
protocol that uses it upgrade together.

If you would rather not write serialize functions by hand,
[Schema](https://github.com/mas-bandwidth/schema) generates them for Dart
and many other languages from one definition of your data. The code it
generates for Dart carries its own bit reader and writer, so it does not
need this library.

If this library helps you, **[please support it](https://www.patreon.com/MasBandwidth/membership)**

## Getting it

serialize.dart ships as source today. The implementation is ready and the
package is not yet published: `pubspec.yaml` names it `serialize`, and nothing
under that name exists on pub.dev. Publishing it there is a separate round.

Depend on it from git, which gives you the same `package:serialize/` imports a
published package would:

```yaml
dependencies:
  serialize:
    git:
      url: https://github.com/mas-bandwidth/serialize.dart.git
      ref: v2.2.0
```

```dart
import 'package:serialize/serialize.dart';
```

Pure Dart, zero dependencies, SDK 3.9 or newer. Pin a release tag as above
rather than tracking `main`. The newest is on the
[releases page](https://github.com/mas-bandwidth/serialize.dart/releases): a
release states a format version, and two endpoints interoperate only when they
carry the same one.

## The surface

The complete family operation set, on three streams sharing one
bool-returning serialize surface — `WriteStream`, `ReadStream` and
`MeasureStream` — so a single serialize function writes, reads and
measures. Values travel in `Ref<T>` holders (Dart has no by-reference
parameters). [USAGE.md](USAGE.md) teaches every operation by example.

- **Raw bits**: `serializeBits` (1–32), `serializeBits64` (1–64),
  `serializeAlign`.
- **Ranged integers**: `serializeInt`, `serializeInt64`,
  `serializeInt128` — offset from min in exactly the bit length of the
  range, unsigned-domain arithmetic so ranges wider than 2^63/2^127 are
  exact, zero bits for a degenerate `min == max` range on every width.
- **Unsigned helpers and bool**: `serializeUint8` / `16` / `32` / `64`,
  `serializeUint128` (the `UInt128` pair type), `serializeBool`.
- **Floats**: `serializeFloat` and `serializeDouble`, finite values only,
  every one bit exact — negative zero and the subnormals included; NaN and
  the infinities are refused on read, tested on the raw bits;
  `serializeCompressedFloat`, quantizing in float32 with the standard's
  two roundings on each side, and refusing a decode that is not finite.
- **Bytes and strings**: `serializeBytes` (aligned bulk copy, count
  agreed, not transmitted); `serializeString` (UTF-8 on the wire, payload
  validated on read in every mode, real text in every script round
  tripped byte for byte: no normalization, no stripped byte order mark).
- **The end**: `serializeEnd`, read after the last field of a packet's
  top-level object: a whole byte left over is refused, and so is a set bit
  in the final byte's padding. Writing or measuring it costs nothing.
- **Refusal reasons**: `ReadStream.refusal` names the rule behind the first
  refusal, a `Refusal` from the standard's closed list, spelled by
  `Refusal.name` exactly as the standard spells it (`past_end`,
  `value_out_of_range`, `nonzero_padding`, `trailing_data`,
  `non_finite_float`, `invalid_utf8`, `embedded_nul`, `non_canonical`,
  and `rejected` for the caller's own refusal).
- **The relative integer**: `serializeIntRelative` — the flag ladder for
  strictly increasing sequences, one bit for a difference of 1. The domain
  is 0 to 2^31 - 1 inclusive, checked on read in every tier, and the
  absolute tier refuses a difference a bounded tier carries.
- **Fixed point**: `serializeFixed` at 8/16/32/64-bit storage and
  `serializeFixed128` at 128-bit storage — Q formats, the raw scaled
  integer as an exact ranged offset, byte identical to `serializeInt64`
  wherever storage fits 64 bits.
- **Nested objects**: `serializeObject` over a `Serializable` — inline
  composition that contributes no bytes of its own, with no framing,
  length prefix or alignment inserted around it.
- **Write misuse traps**: every write and measure contract (ranges, bit
  widths, finite floats, declarations, UTF-8 text, room) is an `assert`,
  an `AssertionError` at the call under `--enable-asserts`, and never a
  latched reason (reference IMPLEMENTING.md U9). `copyString` bounds text
  to what a `serializeString` buffer size accepts.
- **Range pricing**: `bitsRequired`, `bitsRequired64`, `bitsRequired128`,
  and `valueFitsInBits`, the write-side bound on a raw bit field.
- **128-bit values**: `Int128` and `UInt128`, two's complement pairs of
  64-bit halves, mirroring the family's emulated pair types.
- **The bitpacker underneath**: `BitWriter` and `BitReader`, the family
  wire on Dart's native 64-bit integers. The reader prices its windows
  **inside** the buffer — any data length is supported, no slack past the
  data required.

Pure Dart, zero dependencies. It runs on the Dart VM, in AOT builds, and on
the web through dart2wasm, where Dart's `int` is still a 64-bit integer: CI
runs the whole corpus there too. dart2js, whose `int` is a JavaScript
double, refuses to compile the library, so no 64-bit value is ever rounded
through a double.

## Quick example

```dart
class Player {
  final health = Ref<int>(0);
  final alive = Ref<bool>(false);
  final heading = Ref<double>(0);
}

bool serializePlayer(BitStream stream, Player player) {
  return stream.serializeInt(player.health, 0, 100) &&
      stream.serializeBool(player.alive) &&
      stream.serializeFloat(player.heading) &&
      stream.serializeEnd(); // the packet ends here: nothing may follow
}

final writer = WriteStream(Uint8List(64)); // length a multiple of 8
serializePlayer(writer, player);           // -> true
writer.flush();                            // always flush before touching the bytes
final wire = writer.data();                // 5 bytes: 7 + 1 + 32 bits

final reader = ReadStream(wire);           // any length, no slack required
serializePlayer(reader, decoded);          // -> true
reader.refusal;                            // null: nothing was refused
```

## Toolchain

The Dart SDK is pinned per project, not taken from the system:
[tending/PINS.md](tending/PINS.md) records the exact version, download
URL and SHA-256. `dist/` is gitignored — re-fetch by the pinned URL,
verify the hash, and unpack so the SDK sits at
`dist/dart-sdk-3.13.2/bin/dart`. Every command below uses that binary.

## Testing

```
dist/dart-sdk-3.13.2/bin/dart run test/all.dart                    # release shape
dist/dart-sdk-3.13.2/bin/dart --enable-asserts run test/all.dart   # checked shape
```

The suite runs every vector in [conformance/](conformance) — the shared
corpus vendored from the C++ reference, one file per covered operation —
through this reader, writer and measure. The runner discovers the
directory rather than naming its files, and a vector whose operation it
cannot drive fails rather than being skipped. An accepted vector must
yield the stated value and consume the stated bits; a vector marked
`writer = canonical` must re-emit the whole stream byte for byte, flush
included; a vector carrying `writer_input` must emit its bytes when the
writer is handed that input; a sequence stating `measure_at_least` must
measure at least that; and a refused vector must refuse for the reason it
states, leave the caller's scalar destination untouched, and leave the
stream terminal, which is checked by issuing a further read and requiring
it to fail, consume no bits and write nothing. Nothing in it is
regenerated here, so it can convict this port rather than agree with it.

The instrument is proven to respond. `tool/conformance_controls.dart`
builds a scratch copy of this library with one refusal rule deleted, once
per rule the standard names, runs the real corpus through it, and requires
the vectors that fail to be exactly the ones its
`conformance-controls/<rule>.expected` lists; and
it points the runner at a vector whose operation does not exist, which must
go red. `tool/web_conformance.dart` runs the same corpus on the web target.

```
dist/dart-sdk-3.13.2/bin/dart run tool/conformance_controls.dart
dist/dart-sdk-3.13.2/bin/dart run tool/web_conformance.dart   # needs Node
```

[`interop/`](interop) takes it further: the CI `interop` job builds the C++
reference at a pinned release and runs it head to head with this port. Both
halves write the same boundary message — every operation the standard
defines, at its boundary values — and the files must be byte identical;
each then decodes the other's bytes and re-encodes them exactly; both must
refuse every truncation of the other's stream; and both run the corpus. The
release candidate in this repository exchanges bytes with the reference on
every push, so wire compatibility is measured rather than asserted.

Beside it the suite pins the family's golden vectors byte for byte — the
golden wire message covering every operation class, the discriminating
compressed-float vectors (bit patterns, not tolerances), the string
pins, every relative-integer tier, and the fixed point
shapes at every group count — plus per-primitive unit suites, refusal
proofs for hostile input, terminal-failure proofs, and the measure bound.
Run it in both assert modes: writer contracts live in asserts, so the two
runs cover both the checked and release shapes of the library (see
[USAGE.md](USAGE.md#writes-trust-reads-validate)).

[`fuzz/`](fuzz) is the fuzz differential, the family's pattern for a
language with no native coverage-guided fuzzer. A Go host generates random
programs over every operation and holds this port to serialize.go v2
(pinned in `fuzz/go.mod`): identical writer bytes, each reader decoding the
other's bytes, a measure that never under-measures, and on mutated or
arbitrary bytes both readers agreeing on whether, where and why they stop.
CI runs it for 60 s per push, and nightly for an hour on a fresh seed. Its
negative control writes every int range one bit wider and must go red. It
needs Go and the Dart SDK (`DART`, default `dart` on PATH):

```
cd fuzz && go test -run TestDifferentialAgainstSerializeGo -v .   # one fixed round
cd fuzz && go test -run TestDifferentialAgainstSerializeGo -v . -duration 60s
tool/fuzz_negative_control.sh
```

## License

[BSD 3-Clause](LICENSE), © Más Bandwidth LLC.

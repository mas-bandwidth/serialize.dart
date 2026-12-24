// The relative-integer ladder: every tier boundary, the final absolute
// tier, the ordering refusal — the absolute form carries no ordering
// guarantee of its own — the domain, 0 to 2^31 - 1 inclusive, which the
// reader checks after reconstructing in every tier, and the canonical tier:
// the absolute form carrying a difference a bounded tier takes is refused.
//
// The shared corpus (conformance/int_relative.txt, run by conformance_test)
// is the authority on the domain refusals; these are the port's own reads of
// the same rules, plus the checked-build contract on previous.

import 'dart:typed_data';

import 'package:serialize/serialize.dart';
import 'package:serialize/src/bits.dart' show intRelativeMax;

import 'harness.dart';

void run() {
  test('serializeIntRelative: every tier boundary round trips at its cost', () {
    // (difference, expected bits): flags + payload per STANDARD.md's table
    const cases = [
      (1, 1), // '1'
      (2, 2 + 2), (5, 2 + 2), // '01' + 2
      (6, 3 + 4), (21, 3 + 4), // '001' + 4
      (22, 4 + 8), (277, 4 + 8), // '0001' + 8
      (278, 5 + 12), (2000, 5 + 12), (4373, 5 + 12), // '00001' + 12
      (4374, 6 + 16), (69909, 6 + 16), // '000001' + 16
      (69910, 6 + 32), (1000000, 6 + 32), // '000000' + 32 raw
    ];
    const previous = 100;
    for (final (difference, bits) in cases) {
      final current = previous + difference;
      final writer = WriteStream(Uint8List(16));
      expect(
        writer.serializeIntRelative(previous, Ref<int>(current)),
        'write difference $difference',
      );
      writer.flush();
      expectEquals(
        writer.bitsProcessed,
        bits,
        'bits for difference $difference',
      );
      final reader = ReadStream(writer.data());
      final read = Ref<int>(0);
      expect(
        reader.serializeIntRelative(previous, read),
        'read difference $difference',
      );
      expectEquals(read.value, current, 'round trip difference $difference');

      // and the measure stream prices the ladder exactly
      final measure = MeasureStream();
      measure.serializeIntRelative(previous, Ref<int>(current));
      expectEquals(measure.bitsProcessed, bits, 'measured ladder cost');
    }
  });

  test('serializeIntRelative: every difference costs exactly its tier', () {
    // each bounded tier holds exactly a power of two values, so its payload
    // wastes no bit (serialize.h test_int_relative_tiers). One value too many
    // in any tier costs that tier a bit (format 2.0 did, in all five), and
    // one too few moves its neighbour, so either goes red here
    const tiers = [
      (1, 1),
      (5, 4),
      (21, 7),
      (277, 12),
      (4373, 17),
      (69909, 22),
      (69910, 38),
    ];
    const previous = 1000;
    var tier = 0;
    var wrong = 0;
    for (var difference = 1; difference <= 69910; difference++) {
      if (difference > tiers[tier].$1) tier++;
      final bits = tiers[tier].$2;
      final current = previous + difference;
      final writer = WriteStream(Uint8List(8));
      if (!writer.serializeIntRelative(previous, Ref<int>(current))) wrong++;
      writer.flush();
      final measure = MeasureStream();
      if (!measure.serializeIntRelative(previous, Ref<int>(current))) wrong++;
      if (writer.bitsProcessed != bits || measure.bitsProcessed != bits) {
        wrong++;
      }
      final reader = ReadStream(writer.data());
      final read = Ref<int>(0);
      if (!reader.serializeIntRelative(previous, read) ||
          read.value != current ||
          !reader.serializeEnd()) {
        wrong++;
      }
    }
    expectEquals(wrong, 0, 'differences off their tier');
    expectEquals(tier, 6, 'every tier was reached');
  });

  test('serializeIntRelative: the final tier refuses current <= previous', () {
    // hand-build a final-tier stream: six zero flags, then 32 raw bits that
    // do not exceed previous
    final writer = WriteStream(Uint8List(8));
    writer.serializeBits(Ref<int>(0), 6); // six zero flags
    writer.serializeBits(Ref<int>(50), 32); // current = 50
    writer.flush();
    final reader = ReadStream(writer.data());
    final read = Ref<int>(0);
    expect(
      !reader.serializeIntRelative(100, read),
      'current <= previous refused',
    );
  });

  test('serializeIntRelative: truncation refuses at every stage', () {
    final read = Ref<int>(0);
    expect(
      !ReadStream(Uint8List(0)).serializeIntRelative(100, read),
      'no flag bit',
    );
    // a single zero byte: all six flags read as zero, then the 32 raw bits
    // of the final tier do not fit the 2 remaining bits
    expect(
      !ReadStream(Uint8List(1)).serializeIntRelative(100, read),
      'final tier truncation refused',
    );
  });

  test('serializeIntRelative: the domain top round trips', () {
    // previous one step below the top of the domain: the one-bit tier lands
    // exactly on 2^31 - 1, which is inside the domain and must be accepted
    final writer = WriteStream(Uint8List(8));
    expect(
      writer.serializeIntRelative(intRelativeMax - 1, Ref<int>(intRelativeMax)),
      'write the domain top',
    );
    writer.flush();
    final reader = ReadStream(writer.data());
    final read = Ref<int>(0);
    expect(
      reader.serializeIntRelative(intRelativeMax - 1, read),
      'read the domain top',
    );
    expectEquals(read.value, intRelativeMax, 'the domain top comes back');
    expectEquals(reader.bitsProcessed, 1, 'one bit');
  });

  test('serializeIntRelative: reconstruction past the domain refuses', () {
    // every tier, driven from a previous that puts the tier's smallest
    // difference past the top of the domain. The reconstruction is checked
    // in each one, so each must refuse with the holder untouched.
    final tiers = <String, List<int>>{
      'one-bit': [0x01],
      'bounded-2': [0x02],
      'bounded-4': [0x04],
      'bounded-8': [0x08, 0x00],
      'bounded-12': [0x10, 0x00, 0x00],
      'bounded-16': [0x20, 0x00, 0x00],
    };
    for (final entry in tiers.entries) {
      final reader = ReadStream(Uint8List.fromList(entry.value));
      final read = Ref<int>(-1);
      expect(
        !reader.serializeIntRelative(intRelativeMax, read),
        '${entry.key}: past the domain refused',
      );
      expectEquals(read.value, -1, '${entry.key}: holder untouched');
    }
  });

  test('serializeIntRelative: the absolute tier reads 32 unsigned bits', () {
    // six zero flags then 32 raw bits. A group with its top bit set is
    // outside the domain — a reader that took it as a signed sequence value
    // would see a negative and a different answer about the same bytes.
    for (final absolute in const [0x80000000, 0xFFFFFFFF]) {
      final writer = WriteStream(Uint8List(8));
      writer.serializeBits(Ref<int>(0), 6);
      writer.serializeBits(Ref<int>(absolute), 32);
      writer.flush();
      final reader = ReadStream(writer.data());
      final read = Ref<int>(-1);
      expect(
        !reader.serializeIntRelative(100, read),
        'top bit set is outside the domain',
      );
      expectEquals(read.value, -1, 'holder untouched');
    }

    // and the domain maximum itself is accepted through the same tier
    final writer = WriteStream(Uint8List(8));
    writer.serializeBits(Ref<int>(0), 6);
    writer.serializeBits(Ref<int>(intRelativeMax), 32);
    writer.flush();
    final reader = ReadStream(writer.data());
    final read = Ref<int>(0);
    expect(reader.serializeIntRelative(100, read), 'the domain maximum');
    expectEquals(read.value, intRelativeMax, 'the domain maximum comes back');
    expectEquals(reader.bitsProcessed, 38, 'six flags and 32 raw bits');
  });

  /// Six zero flags, then [absolute] as 32 raw bits: the absolute tier,
  /// built by hand whatever the difference.
  Uint8List absoluteTier(int absolute) {
    final writer = WriteStream(Uint8List(8));
    writer.serializeBits(Ref<int>(0), 6);
    writer.serializeBits(Ref<int>(absolute), 32);
    writer.flush();
    return writer.data();
  }

  test('serializeIntRelative: the absolute tier is canonical', () {
    // a difference the last bounded tier takes, carried in the absolute
    // tier, is a second encoding of the value: refused as non_canonical.
    // Format 1.1 accepted all of these
    for (final difference in const [1, 2, 5, 6, 4374, 69908, 69909]) {
      final reader = ReadStream(absoluteTier(100 + difference));
      final read = Ref<int>(-1);
      expect(
        !reader.serializeIntRelative(100, read),
        'difference $difference refused',
      );
      expectEquals(reader.refusal, Refusal.nonCanonical, 'refusal reason');
      expectEquals(read.value, -1, 'holder untouched');
    }
    // the first difference past the last tier is the absolute tier's own
    final reader = ReadStream(absoluteTier(100 + 69910));
    final read = Ref<int>(0);
    expect(reader.serializeIntRelative(100, read), 'difference 69910');
    expectEquals(read.value, 100 + 69910, 'comes back');
  });

  test('serializeIntRelative: the domain comes before the canonical tier', () {
    // a current past the domain is value_out_of_range whatever its
    // difference: previous at the top of the domain, current one above it,
    // a difference of one, which a reader testing the difference first, or
    // subtracting in 32 bits, would call non_canonical
    final reader = ReadStream(absoluteTier(0x80000000));
    expect(
      !reader.serializeIntRelative(intRelativeMax, Ref<int>(0)),
      'refused',
    );
    expectEquals(reader.refusal, Refusal.valueOutOfRange, 'refusal reason');
    // and a current not above previous is value_out_of_range too
    final equal = ReadStream(absoluteTier(100));
    expect(!equal.serializeIntRelative(100, Ref<int>(0)), 'equal refused');
    expectEquals(equal.refusal, Refusal.valueOutOfRange, 'refusal reason');
  });

  test('serializeIntRelative: previous outside the domain', () {
    // on read a bad declaration refuses as value_out_of_range in every build
    // (IMPLEMENTING.md U7, U16); on write it is caller error, asserted
    for (final previous in [1 << 31, -1]) {
      final read = Ref<int>(5);
      final reader = ReadStream(Uint8List(8));
      expect(!reader.serializeIntRelative(previous, read), 'read $previous');
      expectEquals(reader.refusal, Refusal.valueOutOfRange, 'reason');
      expectEquals(read.value, 5, 'the holder is untouched');
    }
    if (!assertsEnabled) {
      return; // release builds perform no write-side validation
    }
    expectThrows(
      () => WriteStream(
        Uint8List(8),
      ).serializeIntRelative(1 << 31, Ref<int>((1 << 31) + 1)),
      'the writer holds the same domain',
    );
  });
}

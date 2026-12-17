import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/features/complaints/presentation/screens/complaint_create_screen.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test('non-JPEG gallery photos are reported instead of silently dropped',
      () {
    final result = splitJpegPhotos([
      XFile('/storage/a.jpg'),
      XFile('/storage/b.PNG'),
      XFile(r'C:\pics\c.heic'),
      XFile('/storage/d.jpeg'),
    ]);
    expect(result.accepted.map((f) => f.path), ['/storage/a.jpg', '/storage/d.jpeg']);
    expect(result.skippedNames, ['b.PNG', 'c.heic']);
  });
}

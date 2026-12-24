import { unifiedDataChannel, uniformDataStruct, uniformTypeDescriptor } from '@kit.ArkData';

export function droppedFile(event: DragEvent, imageOnly: boolean): string {
  try {
    const data = event.getData() as unifiedDataChannel.UnifiedData;
    const records = data.getRecords();
    if (records.length !== 1) {
      return '';
    }
    const record = records[0];
    const uriType = uniformTypeDescriptor.UniformDataType.FILE_URI;
    let uri = '';
    if (record.getTypes().includes(uriType)) {
      const file = record.getEntry(uriType) as uniformDataStruct.FileUri;
      if (imageOnly && !uniformTypeDescriptor.getTypeDescriptor(file.fileType)
        .belongsTo(uniformTypeDescriptor.UniformDataType.IMAGE)) {
        return '';
      }
      uri = file.oriUri;
    } else if (imageOnly && record instanceof unifiedDataChannel.Image) {
      uri = record.imageUri;
    } else if (!imageOnly && record instanceof unifiedDataChannel.File) {
      uri = record.uri;
    }
    if (!uri.startsWith('file://') || uri.startsWith('file:///') || uri.includes('..')) {
      return '';
    }
    if (imageOnly) {
      return uri;
    }
    return /[.]zip$/i.test(uri) ? uri : '';
  } catch (_error) {
    return '';
  }
}

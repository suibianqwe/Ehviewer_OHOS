import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';

export function stripFileScheme(path: string): string {
  return path.indexOf('file://') === 0 ? path.substring('file://'.length) : path;
}

export function readerImageFileName(index: number, sourcePath: string, sourceUrl: string): string {
  const ext = readerImageExtension(sourcePath.length > 0 ? sourcePath : sourceUrl);
  return 'ehviewer_page_' + (index + 1).toString() + ext;
}

export function readerProcessedImageFileName(index: number): string {
  return 'ehviewer_page_' + (index + 1).toString() + '.jpg';
}

export function readerImageExtension(value: string): string {
  const lower = value.toLowerCase();
  const queryIndex = lower.indexOf('?');
  const clean = queryIndex >= 0 ? lower.substring(0, queryIndex) : lower;
  const slash = clean.lastIndexOf('/');
  const dot = clean.lastIndexOf('.');
  if (dot > slash && dot >= 0) {
    const ext = clean.substring(dot);
    if (ext === '.jpg' || ext === '.jpeg' || ext === '.png' || ext === '.webp' || ext === '.gif') {
      return ext;
    }
  }
  return '.jpg';
}

export function albumImageFileType(sourcePath: string): string {
  const extension = readerImageExtension(sourcePath);
  if (extension === '.jpeg') {
    return 'jpeg';
  }
  if (extension === '.jpg') {
    return 'jpeg';
  }
  if (extension === '.png') {
    return 'png';
  }
  if (extension === '.webp') {
    return 'webp';
  }
  if (extension === '.gif') {
    return 'gif';
  }
  return 'jpeg';
}

export function addUniquePath(paths: string[], path?: string): void {
  if (path === undefined || path.length === 0) {
    return;
  }
  const clean = stripFileScheme(path);
  if (clean.length === 0) {
    return;
  }
  for (let i = 0; i < paths.length; i++) {
    if (paths[i] === clean) {
      return;
    }
  }
  paths.push(clean);
}

export function removeFileIfExists(path: string): boolean {
  if (path.length === 0) {
    return false;
  }
  try {
    if (!fs.accessSync(path)) {
      return false;
    }
    fs.unlinkSync(path);
    return true;
  } catch (error) {
    return false;
  }
}

export async function copyFileContent(sourcePath: string, targetUri: string): Promise<boolean> {
  let sourceFile: fs.File | undefined = undefined;
  let targetFile: fs.File | undefined = undefined;
  try {
    sourceFile = await fs.open(sourcePath, fs.OpenMode.READ_ONLY);
    // A picker URI can refer to the source itself. Never truncate before comparing open files.
    targetFile = await fs.open(targetUri, fs.OpenMode.READ_WRITE);
    const source = await fs.stat(sourceFile.fd);
    const target = await fs.stat(targetFile.fd);
    if (source.size <= 0) return false;
    if (source.ino === target.ino && source.size === target.size) return true;
    await fs.copyFile(sourceFile.fd, targetFile.fd);
    return true;
  } catch (error) {
    return false;
  } finally {
    if (sourceFile !== undefined) {
      await fs.close(sourceFile).catch(() => {});
    }
    if (targetFile !== undefined) {
      await fs.close(targetFile).catch(() => {});
    }
  }
}

export async function packPixelMapContent(pixelMap: image.PixelMap, targetUri: string): Promise<boolean> {
  let targetFd = -1;
  let imagePacker: image.ImagePacker | undefined = undefined;
  try {
    const targetFile: fs.File = await fs.open(targetUri, fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    targetFd = targetFile.fd;
    imagePacker = image.createImagePacker();
    await imagePacker.packToFile(pixelMap, targetFd, {
      format: 'image/jpeg',
      quality: 100,
      desiredDynamicRange: image.PackingDynamicRange.AUTO
    });
    return true;
  } catch (_error) {
    return false;
  } finally {
    if (imagePacker !== undefined) {
      try {
        await imagePacker.release();
      } catch (_error) {
      }
    }
    if (targetFd >= 0) {
      try {
        await fs.close(targetFd);
      } catch (_error) {
      }
    }
  }
}

// Mirror and archive committed gallery data only, including hidden metadata and covers.
export function isPendingDownloadFile(name: string): boolean {
  return name.endsWith('.part') || /\.tmp\.\d+\.\d+$/.test(name);
}

export function needsMirrorUpload(name: string, size: number, mtime: number, remoteSize: number,
  remoteTime: number): boolean {
  if (remoteTime > mtime) return false;
  if (remoteSize !== size) return true;
  // A metadata edit or a new cover can keep exactly the same byte length.
  return mtime > remoteTime && (name === '.thumb' || name === '.ehviewer' || name === '.ehviewer.json');
}

/**
 * @fileoverview RayburstCache's download cache: the engine stages unfinished
 * downloads in the temporary files directory and moves each one to its save
 * folder once complete. The desktop checks that the directory is usable.
 */
import { invoke } from '@tauri-apps/api/core'
import { getErrorMessage } from '@shared/utils/errorMessage'

/** Why `path` cannot hold the download cache, or null when it can (an empty path turns the cache off). */
export async function tempFilesDirProblem(path: string): Promise<string | null> {
  try {
    await invoke('check_temp_files_dir', { path })
    return null
  } catch (error) {
    if (typeof error === 'object' && error !== null && 'Io' in error) return String(error.Io)
    return getErrorMessage(error)
  }
}

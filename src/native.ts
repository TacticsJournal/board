/**
 * The iOS app.
 *
 * The app runs this same bundle inside Capacitor's WebKit shell. Two things
 * a browser does for free do not work there: an `<a download>` click goes
 * nowhere, and the page has no server of its own to call. This file is where
 * the board asks which world it is in. In the app it hands files to the
 * native share sheet, which offers Save Image, Save to Files, AirDrop and
 * every other app, and sends the board's own requests natively.
 */

import { Capacitor, CapacitorHttp, SystemBars, SystemBarsStyle } from '@capacitor/core'
import { Directory, Filesystem } from '@capacitor/filesystem'
import { Share } from '@capacitor/share'

/** True inside the iOS (or any Capacitor native) app, false in a browser. */
export const IS_NATIVE_APP = Capacitor.isNativePlatform()

/** The hosted Board. The app's links point here, and its requests come from here. */
const HOSTED_BOARD = 'https://board.tacticsjournal.com'

/** Where a link to this board should lead. The app's own origin opens nowhere else. */
export const BOARD_ORIGIN = IS_NATIVE_APP ? HOSTED_BOARD : globalThis.location?.origin ?? HOSTED_BOARD

/**
 * `fetch` for the few calls that go to Tactics Journal. A browser uses its own.
 * The app's page lives on `capacitor://localhost`, where a relative path finds
 * no server and another site's reply is blocked, so the app sends these
 * natively, from the hosted Board's address. JSON bodies only.
 */
export const boardFetch: typeof fetch = IS_NATIVE_APP ? nativeFetch : (input, init) => fetch(input, init)

async function nativeFetch(input: RequestInfo | URL, init: RequestInit = {}): Promise<Response> {
  const url = new URL(input instanceof Request ? input.url : String(input), HOSTED_BOARD)
  const headers = Object.fromEntries(new Headers(init.headers).entries())
  const response = await CapacitorHttp.request({
    url: url.href,
    method: init.method || 'GET',
    headers: { ...headers, Origin: HOSTED_BOARD },
    ...(typeof init.body === 'string' ? { data: JSON.parse(init.body) } : {}),
    connectTimeout: 30_000,
    readTimeout: 30_000,
  })
  const body = typeof response.data === 'string' ? response.data : JSON.stringify(response.data)
  const empty = [204, 205, 304].includes(response.status)
  return new Response(empty ? null : body, { status: response.status })
}

/** Keep the clock and battery readable on the board's theme, not the phone's. */
export function syncNativeStatusBar(dark: boolean): void {
  if (!IS_NATIVE_APP) return
  // Dark is light text on a dark bar.
  void SystemBars.setStyle({ style: dark ? SystemBarsStyle.Dark : SystemBarsStyle.Light }).catch(() => {})
}

function blobToBase64(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => {
      const result = String(reader.result || '')
      resolve(result.slice(result.indexOf(',') + 1))
    }
    reader.onerror = () => reject(reader.error || new Error('Could not read the file.'))
    reader.readAsDataURL(blob)
  })
}

async function hrefToBlob(href: string): Promise<Blob> {
  const response = await fetch(href)
  return await response.blob()
}

/** A name the filesystem accepts, keeping the extension the share sheet reads. */
function safeName(filename: string): string {
  return filename.replace(/[\\/:*?"<>|]+/g, '-').trim() || 'board-export'
}

/**
 * Writes the files to the app's cache and opens the share sheet on them.
 * Resolves true once the sheet was shown, whether or not the person then
 * picked anything; false when the files could not be handed over.
 */
export async function nativeShareFiles(files: readonly { source: Blob | string; name: string }[], title?: string): Promise<boolean> {
  try {
    const uris: string[] = []
    for (const file of files) {
      const blob = typeof file.source === 'string' ? await hrefToBlob(file.source) : file.source
      const written = await Filesystem.writeFile({
        path: `exports/${safeName(file.name)}`,
        data: await blobToBase64(blob),
        directory: Directory.Cache,
        recursive: true,
      })
      uris.push(written.uri)
    }
    try {
      await Share.share({ files: uris, title })
    } catch (err) {
      // Closing the sheet is a choice, not a failure.
      const message = err instanceof Error ? err.message : String(err)
      if (!/cancel/i.test(message)) throw err
    }
    return true
  } catch {
    return false
  }
}

/** One file through the share sheet. */
export function nativeShareFile(source: Blob | string, filename: string): Promise<boolean> {
  return nativeShareFiles([{ source, name: filename }])
}

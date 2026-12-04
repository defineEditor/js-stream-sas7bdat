# js-stream-sas7bdat

js-stream-sas7bdat is a TypeScript library for streaming and processing datasets through the ReadStat C library in Node.js.

It supports these formats:

- SAS: `.sas7bdat`
- Stata: `.dta`
- SPSS: `.sav`, `.zsav`, `.por`

The metadata shape follows CDISC Dataset-JSON 1.1 conventions.

## Features

- Read metadata from SAS, Stata, and SPSS datasets
- Read rows as arrays or keyed objects
- Stream records with async iteration
- Project selected columns
- Filter rows with `js-array-filter`
- Compute unique values per column
- Auto-detect reader type from the file extension

## Installation

```sh
npm install js-stream-sas7bdat
```

## Building Node extension

To build the node native extension:
```sh
npm run build
```

On Windows, `libiconv` must be provided separately. Place `iconv.h` in `src/binding/libiconv/include` and `libiconv.lib` in `src/binding/libiconv/x32` (ia32) and `src/binding/libiconv/x64` (x64).

To cross-compile Windows binaries from Linux, use a MinGW-w64 toolchain. If `src/binding/libiconv-for-Windows/libiconv` is present, the helper script will build GNU libiconv from source with MinGW and stage it under `.cross-cache/win-cross/libiconv/...`, which avoids MSVC-specific static library issues such as unresolved `__security_cookie`.

The helper also downloads the matching Windows `node.lib` automatically from `nodejs.org/dist` into `.cross-cache/win-cross/node/...` and converts it into a MinGW delay-load import library (`libnode_delay.a`). Combined with `src/binding/win_delay_load_hook_mingw.cc`, this resolves Node-API and zlib imports against the running host executable (`node.exe`, `electron.exe`, or a packaged Electron app) rather than hard-linking `node.exe`. You can still override the input import library by setting `NODE_LIB_PATH` explicitly.

The cross-build flags statically link the MinGW `libgcc` and `libstdc++` runtimes so the `.node` file does not require shipping `libgcc_s_seh-1.dll` or `libstdc++-6.dll` alongside it.

Example:

```sh
npm run prebuild-win-cross-x64
```

For 32-bit Windows builds:

```sh
npm run prebuild-win-cross-ia32
```

The helper scripts expect the matching MinGW compiler triplets (`x86_64-w64-mingw32-*` for x64 and `i686-w64-mingw32-*` for ia32) to be installed and available on `PATH`. If you want to target a different Node version than the one currently running the build, set `PREBUILD_NODE_VERSION`, for example `PREBUILD_NODE_VERSION=22.22.0 npm run prebuild-win-cross-x64`.

`npm run build` still only compiles the TypeScript layer into `dist/`. If you want one command that does both the TypeScript build and the Windows cross-prebuild step, use `npm run build-win-cross-x64`, `npm run build-win-cross-ia32`, or `npm run build-win-cross`.

To clean `prebuilds/` and rebuild all stripped binaries supported from a Linux x64 host (`linux-x64`, `win32-x64`, and `win32-ia32`), run `npm run prebuild-from-linux-x64` (or `npm run build-from-linux-x64` to also compile TypeScript into `dist/`).

The project includes prebuild binaries which were tested for Linux x64 and Windows x64.

## Usage

### Generic Reader

Use `createDatasetReader` when you want the library to select the correct reader from the file extension.

```ts
import { createDatasetReader } from 'js-stream-sas7bdat';

const dataset = createDatasetReader('/path/to/sample.sav');
const metadata = await dataset.getMetadata();
const { data, lastRow, endReached } = await dataset.getData({ start: 0, length: 10 });
```

### Format-Specific Readers

Use the explicit classes when the dataset type is known.

```ts
import DatasetSas7BDat, {
  DatasetReadStat,
  DatasetSpss,
  DatasetStata,
} from 'js-stream-sas7bdat';

const sasDataset = new DatasetSas7BDat('/path/to/sample.sas7bdat');
const stataDataset = new DatasetStata('/path/to/sample.dta');
const spssDataset = new DatasetSpss('/path/to/sample.zsav');

const genericDataset = new DatasetReadStat('/path/to/sample.dat', {
  format: 'dta',
});
```

The default export remains `DatasetSas7BDat` for backward compatibility.

### Reading Metadata

```ts
const metadata = await dataset.getMetadata();
```

### Reading Rows

```ts
const result = await dataset.getData({
  start: 0,
  length: 500,
  type: 'object',
  filterColumns: ['studyId', 'uSubjId'],
});

console.log(result.data);
console.log(result.lastRow);
console.log(result.endReached);
```

`getData()` returns:

```ts
{
  data: (ItemDataArray | ItemDataObject)[];
  lastRow: number;
  endReached: boolean;
}
```

### Streaming Rows

```ts
for await (const record of dataset.readRecords({
  start: 10,
  bufferLength: 1000,
  type: 'object',
  filterColumns: ['studyId', 'uSubjId'],
})) {
  console.log(record);
}
```

### Filtering Rows

Filtering is supported by `getData()` through the `js-array-filter` package.

```ts
import Filter from 'js-array-filter';
import { createDatasetReader } from 'js-stream-sas7bdat';

const dataset = createDatasetReader('/path/to/sample.sas7bdat');
const metadata = await dataset.getMetadata();

const filter = new Filter('dataset-json1.1', metadata.columns, {
  conditions: [
    { variable: 'AGE', operator: 'gt', value: 55 },
    { variable: 'DCDECOD', operator: 'eq', value: 'STUDY TERMINATED BY SPONSOR' },
  ],
  connectors: ['or'],
});

const filtered = await dataset.getData({
  start: 0,
  length: 100,
  type: 'object',
  filter,
  filterColumns: ['USUBJID', 'DCDECOD', 'AGE'],
});

console.log(filtered.data);
```

A `BasicFilter` object can also be passed as `filter`.

### Getting Unique Values

```ts
const uniqueValues = await dataset.getUniqueValues({
  columns: ['studyId', 'uSubjId'],
  limit: 100,
  bufferLength: 1000,
  sort: true,
  addCount: true,
});

console.log(uniqueValues);
```

## API Summary

### `createDatasetReader(filePath, options?)`

Creates a dataset reader by detecting the file format from the extension.

### `new DatasetReadStat(filePath, options?)`

Creates the generic ReadStat-backed reader.

Options:

- `encoding?: BufferEncoding` default `utf8`
- `checkExists?: boolean` default `false`
- `format?: 'sas7bdat' | 'dta' | 'sav' | 'zsav' | 'por'`

### `getMetadata(forceReload?)`

Returns `Promise<DatasetMetadata>`.

### `getData(props)`

Parameters:

- `start?: number`
- `length?: number` use `-1` to read to the end
- `type?: 'array' | 'object'`
- `filterColumns?: string[]`
- `filter?: Filter | BasicFilter`
- `chunkSize?: number`

Returns a promise resolving to an object with `data`, `lastRow`, and `endReached`.

### `readRecords(props?)`

Parameters:

- `start?: number`
- `bufferLength?: number`
- `type?: 'array' | 'object'`
- `filterColumns?: string[]`

Returns `AsyncGenerator<ItemDataArray | ItemDataObject, void, undefined>`.

### `getUniqueValues(props)`

Parameters:

- `columns: string[]`
- `limit?: number`
- `bufferLength?: number`
- `sort?: boolean`
- `addCount?: boolean`

Returns `Promise<UniqueValues>`.

## Running Tests

```sh
npm test
```

## License
This project is licensed under the MIT License. See the LICENSE file for details.

## Author
Dmitry Kolosov

## Contributing
Contributions are welcome! Please open an issue or submit a pull request for any improvements or bug fixes.

For more details, refer to the source code and the documentation.
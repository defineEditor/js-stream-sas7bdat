/* global process, console */

import fs from 'node:fs';

const targetArch = process.env.npm_config_arch || process.arch;
const win32LibPath = fs.existsSync('src/binding/libiconv/win32/libiconv.lib')
    ? 'src/binding/libiconv/win32/libiconv.lib'
    : 'src/binding/libiconv/x32/libiconv.lib';
const defaultNodeLibPath = targetArch === 'ia32'
    ? 'src/binding/node-lib/win32/node.lib'
    : 'src/binding/node-lib/x64/node.lib';

const values = {
    'target-platform': process.env.npm_config_platform || process.platform,
    'node-lib': process.env.NODE_LIB_PATH || (fs.existsSync(defaultNodeLibPath) ? defaultNodeLibPath : ''),
    'iconv-include':
        process.env.ICONV_INCLUDE_DIR || 'src/binding/libiconv/include',
    'iconv-lib': process.env.ICONV_LIB_PATH || '',
    'iconv-x64': process.env.ICONV_X64_LIB || 'src/binding/libiconv/x64/libiconv.lib',
    'iconv-ia32': process.env.ICONV_IA32_LIB || win32LibPath,
};

const key = process.argv[2];

if (!key || !(key in values)) {
    console.error(`Unsupported build config key: ${key || '(missing)'}`);
    process.exit(1);
}

process.stdout.write(values[key]);
--!strict
--!native
--!optimize 2

local serde = zune.serde
local mem = zune.mem

local function srcLen(src: buffer | string): number
    return if type(src) == "string" then #src else buffer.len(src)
end

local function finishOutput(buf: buffer, written: number, as_string: boolean): buffer | string
    if as_string then
        return buffer.readstring(buf, 0, written)
    end
    if written == buffer.len(buf) then
        return buf
    end
    local out = buffer.create(written)
    buffer.copy(out, 0, buf, 0, written)
    return out
end

local function extractLevel(opts: ({ level: number? } | number)?): number?
    if type(opts) == "table" then
        return opts.level
    end
    return opts
end

local function decompressGrowing(
    decompressFn: (
        dest: buffer,
        destOffset: number,
        src: string | buffer,
        srcOffset: number,
        count: number?
    ) -> number,
    src: buffer | string,
    expected_len: number?
): buffer | string
    local is_str = type(src) == "string"
    if expected_len then
        local dest = buffer.create(expected_len)
        local written = decompressFn(dest, 0, src, 0)
        return finishOutput(dest, written, is_str)
    end
    local cap = math.max(srcLen(src) * 4, 1024)
    while true do
        local dest = buffer.create(cap)
        local ok, result = pcall(decompressFn, dest, 0, src, 0, nil)
        if ok then
            return finishOutput(dest, result :: number, is_str)
        end
        if (result :: any) ~= "no space" or cap >= mem.MAX_SIZE then
            error(result, 0)
        end
        cap = math.min(cap * 2, mem.MAX_SIZE)
    end
end

return {
    base64 = {
        encode = (function(src: buffer | string): buffer | string
            local is_str = type(src) == "string"
            local len = srcLen(src)
            if len == 0 then
                return if is_str then "" else buffer.create(0)
            end
            local dest = buffer.create(serde.base64.calcSize(len))
            local written = serde.base64.encode(dest, 0, src, 0)
            return finishOutput(dest, written, is_str)
        end) :: any,
        decode = (function(src: buffer | string): buffer | string
            local is_str = type(src) == "string"
            local len = srcLen(src)
            if len == 0 then
                return if is_str then "" else buffer.create(0)
            end
            local max_len = ((len + 3) // 4) * 3
            local dest = buffer.create(max_len)
            local written = serde.base64.decode(dest, 0, src, 0)
            return finishOutput(dest, written, is_str)
        end) :: any,
    },
    blake2 = {
        b128 = function(input: string | buffer, encoding: ("hex" | "base64")?): buffer | string
            local hash = zune.crypto.createHash("blake2b128")
            hash:update(input)
            return hash:digest(((encoding :: string) or "binary"))
        end,
    },
    datetime = require("@self/datetime"),
    json = require("./luau/json"),
    lz4 = {
        compress = (function(src: buffer | string): buffer | string
            local is_str = type(src) == "string"
            local dest = buffer.create(serde.lz4.calcSize(srcLen(src)))
            local written = serde.lz4.compress(dest, 0, src, 0)
            return finishOutput(dest, written, is_str)
        end) :: any,
        decompress = (function(src: buffer | string, len: number): buffer | string
            local is_str = type(src) == "string"
            local dest = buffer.create(len)
            local written = serde.lz4.decompress(dest, 0, src, 0)
            return finishOutput(dest, written, is_str)
        end) :: any,
        compressFrame = (function(src: buffer | string, opts: ({ level: number? } | number)?): buffer | string
            local is_str = type(src) == "string"
            local dest = buffer.create(serde.lz4.calcFrameSize(srcLen(src)))
            local written = serde.lz4.compressFrame(dest, 0, src, 0, nil, extractLevel(opts))
            return finishOutput(dest, written, is_str)
        end) :: any,
        decompressFrame = (function(src: buffer | string, len: number?): buffer | string
            return decompressGrowing(serde.lz4.decompressFrame, src, len)
        end) :: any,
    },
    md5 = function(input: string)
        local hash = zune.crypto.createHash("md5")
        hash:update(input)
        return hash:digest("hex")
    end,
    mem = mem,
    sink = require("./luau/sink"),
    stream = require("./luau/stream"),
    task = zune.task,
    zlib = {
        compress = (function(src: buffer | string, opts: ({ level: number? } | number)?): buffer | string
            local is_str = type(src) == "string"
            local dest = buffer.create(serde.zlib.calcSize(srcLen(src)))
            local written = serde.zlib.compress(dest, 0, src, 0, nil, extractLevel(opts))
            return finishOutput(dest, written, is_str)
        end) :: any,
        decompress = (function(src: buffer | string, len: number?): buffer | string
            return decompressGrowing(serde.zlib.decompress, src, len)
        end) :: any,
    },
    zstd = {
        compress = (function(src: buffer | string, opts: ({ level: number? } | number)?): buffer | string
            local is_str = type(src) == "string"
            local dest = buffer.create(serde.zstd.calcSize(srcLen(src)))
            local written = serde.zstd.compress(dest, 0, src, 0, nil, extractLevel(opts))
            return finishOutput(dest, written, is_str)
        end) :: any,
        decompress = (function(src: buffer | string, len: number?): buffer | string
            return decompressGrowing(serde.zstd.decompress, src, len)
        end) :: any,
    },
}

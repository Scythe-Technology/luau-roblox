--!strict
local fs = require("@zune/fs")
local testing = require("@zune/testing")

local test = testing.test

local xml = require("@roblox/dom/xml")
local binary = require("@roblox/dom/binary")
local roblox = require("@roblox/dom/roblox")
local reflection = require("@roblox/reflection")

local RobloxPropertyTypeNameMap = {}
for name: string, value: number in roblox.PropertyTypes :: { [string]: number } do
    RobloxPropertyTypeNameMap[value] = name
end

local function getPropertyTypeName(type: number): string
    return (assert(RobloxPropertyTypeNameMap[type], "Unknown property type"))
end

local function fuzzyEq(a: number, b: number): boolean
    return math.abs(a - b) < 0.00001
end

local function assetContentMapsMatch(a: any, b: any): (boolean, string)
    if type(a) ~= "table" or type(b) ~= "table" then
        return false, "value is not an AssetContentMap"
    end
    if a.BundleAssetId ~= b.BundleAssetId then
        return false, `bundle id {tostring(a.BundleAssetId)} != {tostring(b.BundleAssetId)}`
    end
    if #a.Entries ~= #b.Entries then
        return false, `entry count {#a.Entries} != {#b.Entries}`
    end
    local by_key: { [string]: string } = {}
    for _, entry in a.Entries do
        if by_key[entry.Key] ~= nil then
            return false, `duplicate key '{entry.Key}'`
        end
        by_key[entry.Key] = entry.Data
    end
    for _, entry in b.Entries do
        local data = by_key[entry.Key]
        if data == nil then
            return false, `missing key '{entry.Key}'`
        end
        if data ~= entry.Data then
            return false, `data mismatch for '{entry.Key}'`
        end
    end
    return true, ""
end

local function similarProperties(
    className: string,
    prop1: { [string]: roblox.Property },
    prop2: { [string]: roblox.Property },
    outdated: boolean?,
    ignore_content: boolean?
)
    local class: reflection.ClassInfo = reflection:FindClass(className) or ({ Members = {} } :: any)
    local serializable = {}
    for _, member in class.Members do
        if member.MemberType == "Property" then
            serializable[member.Name] = member.Serialization.CanSave
        end
    end
    for name, p1 in prop1 do
        if not serializable[name] then
            continue
        end
        if ignore_content then
            if p1.type == roblox.PropertyTypes.Content then
                continue
            end
        end
        local p2 = prop2[name]
        if not p2 then
            if not outdated then
                return false, `Property '{name}' not found`
            end
            return true, "Supressed"
        end
        if p1.type ~= p2.type then
            return false, `{getPropertyTypeName(p1.type)} != {getPropertyTypeName(p2.type)}`
        end
        if type(p1.value) ~= type(p2.value) then
            return false, "Type mismatch"
        end
        if p1.type == roblox.PropertyTypes.AssetContentMap then
            local same, why = assetContentMapsMatch(p1.value, p2.value)
            if not same then
                return false, `'{name}' {why}`
            end
            continue
        end
        if type(p1.value) == "buffer" or type(p1.value) == "table" then
            continue
        end
        if p1.type == roblox.PropertyTypes.SharedString then
            continue
        end
        if p1.value ~= p2.value then
            if p2.value ~= p2.value and p1.value ~= p1.value then
                continue
            end
            if type(p1.value) == "number" then
                if fuzzyEq(p1.value, p1.value) then
                    continue
                end
            end
            return false, `{tostring(p1.value)} !<{name} = {getPropertyTypeName(p1.type)}>= {tostring(p2.value)}`
        end
    end
    return true, ""
end

local function isSimilar(
    instances1: { roblox.Instance },
    instances2: { roblox.Instance },
    outdated: boolean?,
    ignore_content: boolean?
)
    if #instances1 ~= #instances2 then
        return false
    end
    for i = 1, #instances1 do
        local inst1 = instances1[i]
        local inst2 = instances2[i]
        if not inst1 or not inst2 then
            return false, `Instance {i} missing`
        end
        if inst1.className ~= inst2.className then
            return false, i
        end
        if inst1.referent ~= inst2.referent then
            return false, i
        end
        if inst1.parent ~= inst2.parent then
            return false, i
        end
        local ok, msg = similarProperties(inst1.className, inst1.properties, inst2.properties, outdated, ignore_content)
        if not ok then
            return false, `{i}: {msg}`
        end
    end
    return true
end

local function serializeDeserializeTest(name: string, path: string, outdated: boolean?)
    test(name, function()
        local buf = fs.readFileBytes(path)
        local doc = xml.deserialize(buf)
        local content = xml.serialize(doc)
        local doc2 = xml.deserialize(content)
        assert(isSimilar(doc.instances, doc2.instances, outdated, true))
        local binary_content = binary.serialize(doc)
        local doc3 = binary.deserialize(binary_content, 14)
        assert(buffer.readstring(binary_content, 0, 14) == binary.header, "Mismatch")
        assert(isSimilar(doc.instances, doc3.instances, outdated))
        for _, class in doc.classes do
            local found
            for _, class2 in doc2.classes do
                if class.name == class2.name then
                    assert(class.isService == class2.isService, `Class {class.name} isService mismatch`)
                    found = class2
                    break
                end
            end
            assert(found, `Class {class.name} missing`)
        end
    end)
end

local RBX = "./rbx-test-files"

serializeDeserializeTest("places/all instances 415", `{RBX}/places/all-instances-415/xml.rbxlx`, true)
serializeDeserializeTest("places/baseplate 413", `{RBX}/places/baseplate-413/xml.rbxlx`, true)
serializeDeserializeTest("places/baseplate 454", `{RBX}/places/baseplate-454/xml.rbxlx`, true)
serializeDeserializeTest("places/baseplate 566", `{RBX}/places/baseplate-566/xml.rbxlx`)
local outdated_models = {
    "three-screengui",
    "gui-inset-and-font-migration",
}
for _, sample in fs.entries(`{RBX}/models/`) do
    local outdated = table.find(outdated_models, sample.name) ~= nil
    serializeDeserializeTest(`models/{sample.name}`, `{RBX}/models/{sample.name}/xml.rbxmx`, outdated)
end

return nil

-- core_evidence/server/main.lua

local ESX = nil
local serverBlood = {}
local serverShots = {}

-- ESX initialization (supports both legacy and new ESX)
if Config.NewESX then
    ESX = exports['es_extended']:getSharedObject()
else
    TriggerEvent('esx:getSharedObject', function(obj) ESX = obj end)
end

-- Normalize coordinates regardless of how they arrive from the client
local function normalizeCoords(coords)
    if type(coords) == 'vector3' then
        return coords
    elseif type(coords) == 'table' then
        return vector3(
            coords.x or coords[1] or 0.0,
            coords.y or coords[2] or 0.0,
            coords.z or coords[3] or 0.0
        )
    end
    return vector3(0.0, 0.0, 0.0)
end

-- Build a display name from a DB result row (handles any column combo)
local function buildName(row)
    if not row then return 'Unknown' end
    local parts = {}
    if row.firstname then parts[#parts + 1] = row.firstname end
    if row.lastname  then parts[#parts + 1] = row.lastname  end
    return #parts > 0 and table.concat(parts, ' ') or 'Unknown'
end

-- Query the users table for the configured columns
local function getPlayerInfo(identifier, columns, cb)
    MySQL.Async.fetchAll(
        'SELECT ' .. columns .. ' FROM users WHERE identifier = @id LIMIT 1',
        { ['@id'] = identifier },
        function(result)
            cb(result and result[1] or nil)
        end
    )
end

-- ─── Server Callbacks ───────────────────────────────────────────────────────

-- Returns all active evidence (blood + shells) plus current server time
ESX.RegisterServerCallback('core_evidence:getData', function(source, cb)
    cb({ shots = serverShots, blood = serverBlood, time = os.time() })
end)

-- Returns all archived evidence reports from the DB
ESX.RegisterServerCallback('core_evidence:getStorageData', function(source, cb)
    MySQL.Async.fetchAll(
        'SELECT id, data FROM core_evidence_archive ORDER BY id DESC',
        {},
        function(result)
            cb(result or {})
        end
    )
end)

-- Returns a single archived evidence report by id
ESX.RegisterServerCallback('core_evidence:getReport', function(source, cb, reportId)
    MySQL.Async.fetchAll(
        'SELECT id, data FROM core_evidence_archive WHERE id = @id LIMIT 1',
        { ['@id'] = reportId },
        function(result)
            cb(result or {})
        end
    )
end)

-- ─── Server Events ──────────────────────────────────────────────────────────

RegisterNetEvent('core_evidence:removeBlood')
AddEventHandler('core_evidence:removeBlood', function(t)
    serverBlood[t] = nil
end)

RegisterNetEvent('core_evidence:removeShot')
AddEventHandler('core_evidence:removeShot', function(t)
    serverShots[t] = nil
end)

-- Saves a blood evidence marker to the in-memory store
RegisterNetEvent('core_evidence:saveBlood')
AddEventHandler('core_evidence:saveBlood', function(street, coords, interior)
    local src       = source
    local xPlayer   = ESX.GetPlayerFromId(src)
    if not xPlayer then return end

    local identifier = xPlayer.getIdentifier()
    local safeCoords = normalizeCoords(coords)

    getPlayerInfo(identifier, Config.EvidenceReportInformationBlood, function(row)
        local t = os.time()
        serverBlood[t] = {
            coords     = safeCoords,
            reportInfo = {
                location = street or 'Unknown',
                player   = buildName(row),
                interior = (interior == 0) and 'Exterior' or tostring(interior)
            }
        }
    end)
end)

-- Saves a bullet shell evidence marker to the in-memory store
RegisterNetEvent('core_evidence:saveShot')
AddEventHandler('core_evidence:saveShot', function(street, coords, weaponName, serial, interior)
    local src       = source
    local xPlayer   = ESX.GetPlayerFromId(src)
    if not xPlayer then return end

    local identifier = xPlayer.getIdentifier()
    local safeCoords = normalizeCoords(coords)

    getPlayerInfo(identifier, Config.EvidenceReportInformationBullet, function(row)
        local t = os.time()
        serverShots[t] = {
            coords     = safeCoords,
            bullet     = weaponName or 'Unknown',
            reportInfo = {
                location = street or 'Unknown',
                player   = buildName(row),
                weapon   = weaponName or 'Unknown',
                serial   = serial or 'Unknown',
                interior = (interior == 0) and 'Exterior' or tostring(interior)
            }
        }
    end)
end)

-- Persists an analyzed evidence report to the database
RegisterNetEvent('core_evidence:addEvidenceToStorage')
AddEventHandler('core_evidence:addEvidenceToStorage', function(encodedEvidence)
    MySQL.Async.execute(
        'INSERT INTO core_evidence_archive (data) VALUES (@data)',
        { ['@data'] = encodedEvidence },
        function() end
    )
end)

-- Deletes an archived evidence report by id
RegisterNetEvent('core_evidence:deleteEvidenceFromStorage')
AddEventHandler('core_evidence:deleteEvidenceFromStorage', function(evidenceId)
    MySQL.Async.execute(
        'DELETE FROM core_evidence_archive WHERE id = @id',
        { ['@id'] = evidenceId },
        function() end
    )
end)

-- Checks the last ped in a vehicle for fingerprints and notifies the officer
RegisterNetEvent('core_evidence:LastInCar')
AddEventHandler('core_evidence:LastInCar', function(netId)
    local src     = source
    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then return end

    local pedEntity = NetworkGetEntityFromNetworkId(netId)
    if not pedEntity or pedEntity == 0 then
        TriggerClientEvent('core_evidence:SendTextMessage', src, Config.Text['no_fingerprints_found'])
        return
    end

    -- Match ped entity to a connected player
    local targetPlayer = nil
    for _, playerId in ipairs(ESX.GetPlayers()) do
        if GetPlayerPed(playerId) == pedEntity then
            targetPlayer = ESX.GetPlayerFromId(playerId)
            break
        end
    end

    if not targetPlayer then
        TriggerClientEvent('core_evidence:SendTextMessage', src, Config.Text['no_fingerprints_found'])
        return
    end

    getPlayerInfo(targetPlayer.getIdentifier(), Config.EvidenceReportInformationFingerprint, function(row)
        TriggerClientEvent('core_evidence:addFingerPrint', src, {
            player = buildName(row)
        })
    end)
end)

-- Wipes all active evidence (triggered by rain)
RegisterNetEvent('core_evidence:removeEverything')
AddEventHandler('core_evidence:removeEverything', function()
    serverBlood = {}
    serverShots = {}
end)

-- ─── Periodic cleanup: remove evidence older than 30 minutes ────────────────

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(60000)
        local now = os.time()
        for t in pairs(serverBlood) do
            if now - t > 1800 then serverBlood[t] = nil end
        end
        for t in pairs(serverShots) do
            if now - t > 1800 then serverShots[t] = nil end
        end
    end
end)

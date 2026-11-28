#Requires -Version 7.0
# Archived Phase 3 entry point.
param([Parameter(Mandatory)][ValidateSet('start','close')][string]$Action)

& (Join-Path $PSScriptRoot 'live/session.ps1') -Action $Action -Session wp2

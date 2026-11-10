#!/usr/bin/env python3
"""Create Sugar Cloud: an original 16-bar kawaii future bass sketch.

Uses only Python's standard library, REAPER's ReaSynth, and the file bridge.
Run against an empty project. Synthesized drum audio is written under renders/.
"""
import argparse
from array import array
import json
import math
from pathlib import Path
import random
import struct
import sys
import wave

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import reaperctl
import semantic

BPM = 150
BEAT = 60 / BPM
LENGTH = 64 * BEAT
RATE = 44100


def drums(path):
    rng = random.Random(725)
    left = array('f', [0]) * int((LENGTH + 2) * RATE)
    right = array('f', [0]) * len(left)

    def hit(beat, kind, gain=1, pan=0):
        duration = {'kick': .52, 'snare': .28, 'hat': .065,
                    'open': .23, 'spark': .5, 'crash': 1.2}[kind]
        start = round(beat * BEAT * RATE)
        phase, previous = 0., 0.
        gl, gr = math.sqrt((1-pan)/2), math.sqrt((1+pan)/2)
        for i in range(round(duration * RATE)):
            t = i / RATE
            noise = rng.uniform(-1, 1)
            high = noise - previous
            previous = noise
            if kind == 'kick':
                frequency = 49 + 125 * math.exp(-t * 55)
                phase += 2 * math.pi * frequency / RATE
                value = .87 * math.sin(phase) * math.exp(-t*9) + .12*high*math.exp(-t*180)
                value = math.tanh(value * 1.5) * .7
            elif kind == 'snare':
                body = math.sin(2*math.pi*185*t) * math.exp(-t*28)
                clap = math.exp(-t*18) * (.5 + .5*math.sin(2*math.pi*65*t)**2)
                value = .55*high*clap + .25*body
            elif kind in ('hat', 'open'):
                rate = 65 if kind == 'hat' else 18
                metal = sum(math.sin(2*math.pi*f*t) for f in (6137, 8071, 10319)) / 3
                value = (.4*high + .2*metal)*math.exp(-t*rate)
            elif kind == 'spark':
                value = .3*math.sin(2*math.pi*1800*t + 3*math.sin(2*math.pi*2700*t))*math.exp(-t*14)
            else:
                value = high*.23*math.exp(-t*4)
            value *= gain * min(1., t*2500)
            j = start+i
            if 0 <= j < len(left):
                left[j] += value*gl
                right[j] += value*gr

    for bar in range(16):
        q = bar*4
        if bar < 4:
            if bar in (0, 2):
                hit(q, 'spark', .45, .5)
            if bar >= 2:
                hit(q+2, 'snare', .25)
                for j in range(4):
                    hit(q+j+.5, 'hat', .2, (-1)**j*.4)
        elif bar < 8:
            hit(q, 'kick', .7)
            hit(q+2, 'snare', .65)
            for j in range(8):
                hit(q+j*.5, 'hat', .3 + .08*(j%2), (-1)**j*.35)
            if bar >= 6:
                for j in range(8 if bar == 6 else 12):
                    spacing = .5 if bar == 6 else .25
                    hit(q+j*spacing, 'snare', .13+j*.025, .1)
        else:
            if bar == 15:
                hit(q, 'kick', .85)
                hit(q, 'crash', .6, -.3)
                hit(q+2, 'snare', .45)
                continue
            for offset, gain in [(0, .95), (1.5, .68), (2.75, .8)]:
                hit(q+offset, 'kick', gain)
            if bar % 2 == 1:
                hit(q+3.5, 'kick', .65)
            hit(q+2, 'snare', .93)
            hit(q+2.035, 'snare', .2, .55)
            for j in range(8):
                hit(q+j*.5+.015*(j%2), 'hat', .36 if j%2 else .22, (-1)**j*.45)
            hit(q+1, 'open', .3, .3)
            hit(q+3, 'open', .32, -.3)
            if bar in (8, 12):
                hit(q, 'crash', .65, -.35)
                hit(q+.5, 'spark', .4, .6)
            if bar in (11, 14):
                for j in range(4):
                    hit(q+3+j*.25, 'snare', .2+j*.07, (j-1.5)*.2)
    # A short stereo noise riser into the drop, with a tiny silent pickup gap.
    for i in range(round(3.5*RATE)):
        t = i/RATE
        progress = t/3.5
        noise = rng.uniform(-1, 1)
        value = noise*.055*progress**2*(.6+.4*math.sin(2*math.pi*(5+progress*15)*t)**2)
        j = round((32*BEAT-3.65)*RATE)+i
        left[j] += value
        right[j] -= value*.75
    peak = max(max(abs(x) for x in left), max(abs(x) for x in right))
    scale = .78/max(peak, .78)
    pcm = bytearray(len(left)*4)
    for i, (a, b) in enumerate(zip(left, right)):
        struct.pack_into('<hh', pcm, i*4, round(a*scale*32767), round(b*scale*32767))
    with wave.open(str(path), 'wb') as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(pcm)
    return {'seconds': len(left)/RATE, 'peak': peak*scale}


def score():
    parts = {name: [] for name in ('cloud_left', 'cloud_right', 'soft_pad', 'sub', 'lead', 'bells')}

    def n(part, beat, duration, pitch, velocity):
        if beat >= 64:
            return
        parts[part].append({'start': round(beat*BEAT, 6),
                            'end': round(min(64, beat+duration)*BEAT, 6),
                            'pitch': pitch, 'velocity': velocity})

    chords = [[62, 65, 69, 72, 76], [58, 62, 65, 69, 72],
              [60, 64, 65, 69, 72], [60, 64, 67, 72, 74]]
    roots = [38, 34, 29, 36]
    motifs = [
        [(0.5,81,.35),(1,84,.35),(1.75,88,.55),(2.5,86,.35),(3.25,84,.5)],
        [(0.25,81,.45),(1,77,.35),(1.75,81,.5),(2.5,84,.4),(3.25,86,.5)],
        [(0.5,84,.35),(1,81,.35),(1.75,79,.5),(2.5,77,.4),(3.25,81,.5)],
        [(0.25,79,.4),(1,76,.35),(1.75,79,.45),(2.5,82,.35),(3.25,79,.5)],
    ]
    for bar in range(16):
        q, c = bar*4, bar%4
        chord, root = chords[c], roots[c]
        # Long, soft colour tones underneath the gated drop chords.
        for p in chord:
            n('soft_pad', q+.05, 3.8, p, 45 if bar < 8 else 35)
        if bar < 8:
            # Music-box arpeggio, increasingly busy in the build.
            offsets = [0, 1, 2, 3] if bar < 4 else [0, .5, 1, 1.5, 2, 2.5, 3, 3.5]
            for i, off in enumerate(offsets):
                pitch = chord[(i*2+bar)%5]+12
                n('bells', q+off, .28, pitch, 70-(i%3)*6)
                n('bells', q+off+.75, .23, pitch, 23)
            n('sub', q, 1.55 if bar < 4 else .7, root, 65)
            if bar >= 4:
                n('sub', q+2.75, .65, root+12, 56)
            if bar >= 6:
                for j in range(8 if bar == 6 else 12):
                    off = j*(.5 if bar == 6 else .25)
                    for p in chord:
                        n('cloud_left', q+off, .16, p, 36+j*2)
                        n('cloud_right', q+off+.008, .16, p, 33+j*2)
        elif bar < 15:
            pattern = [(0.25,.27,67),(.75,.34,86),(1.5,.27,74),(2.25,.23,63),(2.75,.3,88),(3.5,.27,78)]
            for off, dur, vel in pattern:
                for p in chord:
                    n('cloud_left', q+off, dur, p, vel)
                    n('cloud_right', q+off+.009, dur, p, vel-4)
            for off, dur, octave in [(0,.7,0),(1.5,.32,0),(2.75,.45,0),(3.5,.27,12)]:
                n('sub', q+off, dur, root+octave, 88 if off==0 else 74)
        else:
            # Resolve on Fmaj9, rather than leaving the dominant hanging.
            for p in [60, 64, 65, 69, 72]:
                n('cloud_left', q+.1, 3.6, p, 62)
                n('cloud_right', q+.11, 3.6, p, 58)
            n('sub', q, 3.6, 29, 80)
        if bar in (0, 2, 4, 5, 6) or 8 <= bar < 15:
            for off, pitch, dur in motifs[c]:
                if bar < 4:
                    pitch -= 12
                if bar >= 12 and off < 1:
                    pitch += 12
                vel = 83 if bar >= 8 else 55
                n('lead', q+off, dur, pitch, vel)
                n('lead', q+off+.75, dur*.7, pitch, 25)
        if bar >= 8:
            for j, off in enumerate([.5, 1.25, 3]):
                n('bells', q+off, .16, chord[(bar+j)%5]+24, 46)
    for beat, pitch, duration in [(60.25,84,.4),(61,81,.4),(61.75,79,.4),(62.5,77,1.35)]:
        n('lead',beat,duration,pitch,78)
    return parts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--existing-chord-guid', help='reuse one explicitly identified empty probe track')
    args = parser.parse_args()
    directory = ROOT / '.reaper-agent'

    def transport(source):
        return reaperctl.execute_source(source, directory, 20)

    def api(command, data):
        payload, code = semantic.call(command, data, transport)
        if code:
            raise RuntimeError(json.dumps(payload, ensure_ascii=False))
        return payload['result']

    initial = api('inspect', {})
    if initial['tracks']:
        if (len(initial['tracks']) != 1 or initial['tracks'][0]['guid'] != args.existing_chord_guid
                or initial['tracks'][0]['kind'] != 'empty'):
            raise RuntimeError('Use an empty project; existing tracks will not be replaced')
    output = ROOT / 'renders' / 'sugar_cloud'
    output.mkdir(parents=True, exist_ok=True)
    wav = output / 'Sugar Cloud - drums.wav'
    print(json.dumps({'stage': 'synthesizing_drums', 'audio': drums(wav)}), flush=True)
    # REAPER resolves a sibling UNC path from the loaded bridge, independent of WSL names.
    config = {'expected': initial['snapshot'], 'reuse': args.existing_chord_guid or ''}
    setup = 'local config=' + semantic.lua_literal(config) + '\n' + r'''
local r=reaper
local project=r.EnumProjects(-1)
assert(tostring(project)..':'..r.GetTrackGUID(r.GetMasterTrack(project))==config.expected.project_id,
       'Project switched')
assert(r.GetProjectStateChangeCount(project)==config.expected.revision,'Project changed')
local out={}
r.Undo_BeginBlock2(project)
local ok,err=xpcall(function()
  assert(r.SetTempoTimeSigMarker(project,-1,0,-1,-1,150,4,4,false))
  r.GetSetProjectInfo_String(project,'PROJECT_TITLE','Sugar Cloud - kawaii future bass',true)
  local specs={
    {'cloud_left','01 Candy Cloud L',.20,-.48,.498,.016,.105,.65,.72,.15},
    {'cloud_right','02 Candy Cloud R',.20,.48,.502,.019,.12,.62,.68,.18},
    {'soft_pad','03 Marshmallow Pad',.11,0,.5,.09,.22,.8,.22,.52},
    {'sub','04 Bouncy Sub',.30,0,.5,.002,.055,.85,0,.08},
    {'lead','05 Mochi Lead',.22,.06,.5,.003,.065,.35,.08,.48},
    {'bells','06 Star Sprinkles',.17,-.2,.5,.001,.15,.03,0,.12}
  }
  local last=r.TimeMap2_QNToTime(project,64)
  for i,s in ipairs(specs) do
    local t
    if i==1 and config.reuse~='' then
      assert(r.CountTracks(project)==1)
      t=r.GetTrack(project,0)
      assert(r.GetTrackGUID(t)==config.reuse and r.CountTrackMediaItems(t)==0)
    else
      local index=r.CountTracks(project)
      r.InsertTrackAtIndex(index,true); t=r.GetTrack(project,index)
    end
    r.GetSetMediaTrackInfo_String(t,'P_NAME',s[2],true)
    r.SetMediaTrackInfo_Value(t,'D_VOL',s[3])
    r.SetMediaTrackInfo_Value(t,'D_PAN',s[4])
    local f = i==1 and config.reuse~='' and 0 or r.TrackFX_AddByName(t,'ReaSynth (Cockos)',false,-1)
    assert(f>=0,'ReaSynth unavailable')
    -- Raw ReaSynth parameters, discovered from the running stock instrument.
    local params={[0]=s[6],[1]=s[7],[2]=0,[3]=s[9],[4]=s[10],
                  [5]=.40,[6]=.13,[7]=0,[9]=s[8],[10]=.5,[11]=s[5]}
    for p,v in pairs(params) do assert(r.TrackFX_SetParam(t,f,p,v)) end
    if s[1]=='lead' then
      assert(r.TrackFX_SetParam(t,f,2,.12))
      assert(r.TrackFX_SetParam(t,f,6,.085))
    elseif s[1]=='bells' then
      assert(r.TrackFX_SetParam(t,f,6,.045))
    end
    if s[1]=='soft_pad' or s[1]=='lead' or s[1]=='bells' then
      local verb=r.TrackFX_AddByName(t,'ReaVerbate (Cockos)',false,-1)
      assert(verb>=0,'ReaVerbate unavailable')
      local ambience={[0]=s[1]=='soft_pad' and .16 or .23,[1]=1,[2]=.5,
                      [3]=.6,[5]=.015,[6]=.75,[7]=.18}
      for p,v in pairs(ambience) do assert(r.TrackFX_SetParam(t,verb,p,v)) end
    end
    local color = i<4 and r.ColorToNative(249,149,205) or r.ColorToNative(123,216,238)
    r.SetTrackColor(t,color|0x1000000)
    local item=assert(r.CreateNewMIDIItemInProj(t,0,last,false))
    r.SetMediaItemInfo_Value(item,'B_LOOPSRC',0)
    local tk=assert(r.GetActiveTake(item))
    r.GetSetMediaItemTakeInfo_String(tk,'P_NAME','Sugar Cloud / '..s[1],true)
    local _,ig=r.GetSetMediaItemInfo_String(item,'GUID','',false)
    local _,tg=r.GetSetMediaItemTakeInfo_String(tk,'GUID','',false)
    out[s[1]]={item_guid=ig,take_guid=tg,track_guid=r.GetTrackGUID(t)}
  end
  local _,bridge=r.get_action_context()
  -- get_action_context points at bridge.lua during synchronous execution.
  local base=assert(bridge:match('^(.*[/\\])'))
  local index=r.CountTracks(project)
  r.InsertTrackAtIndex(index,true)
  local dt=r.GetTrack(project,index)
  r.GetSetMediaTrackInfo_String(dt,'P_NAME','07 Sugar Drums + Lift',true)
  r.SetTrackColor(dt,r.ColorToNative(255,207,111)|0x1000000)
  r.SetMediaTrackInfo_Value(dt,'D_VOL',.68)
  local source=assert(r.PCM_Source_CreateFromFile(base..'renders/sugar_cloud/Sugar Cloud - drums.wav'),
                      'Cannot load synthesized drums')
  local item=r.AddMediaItemToTrack(dt)
  local tk=r.AddTakeToMediaItem(item)
  r.SetMediaItemTake_Source(tk,source)
  r.SetMediaItemInfo_Value(item,'D_POSITION',0)
  r.SetMediaItemInfo_Value(item,'D_LENGTH',last+2)
  r.GetSetMediaItemTakeInfo_String(tk,'P_NAME','Sugar Cloud / synthesized drums',true)
  for _,section in ipairs({{0,16,'01 Music box'},{16,32,'02 Sugar rush build'},
                            {32,48,'03 Kawaii drop'},{48,64,'04 Sparkle + resolve'}}) do
    r.AddProjectMarker2(project,true,r.TimeMap2_QNToTime(project,section[1]),
                        r.TimeMap2_QNToTime(project,section[2]),section[3],-1,0)
  end
  r.SetMediaTrackInfo_Value(r.GetMasterTrack(project),'D_VOL',1.883649)
  r.GetSet_LoopTimeRange2(project,true,false,0,last+2,false)
  r.SetEditCurPos(0,false,false)
end,debug.traceback)
r.Undo_EndBlock2(project,'Sugar Cloud: instruments and arrangement',-1)
r.TrackList_AdjustWindows(false); r.UpdateArrange()
if not ok then error(err) end
return out
'''
    payload, code = transport(setup)
    if code:
        raise RuntimeError(json.dumps(payload, ensure_ascii=False))
    targets = payload['result']
    parts = score()
    for name, notes in parts.items():
        target = targets[name]
        state = api('inspect', {})['snapshot']
        op = dict(target, op='notes.add', notes=notes)
        del op['track_guid']
        result = api('edit', {'expected': state, 'operations': [op]})
        print(json.dumps({'stage': name, 'notes': len(notes), 'applied': result['applied_count']}), flush=True)
    manifest = {'title': 'Sugar Cloud', 'bpm': BPM, 'bars': 16, 'key': 'F major / D minor',
                'seconds': LENGTH, 'notes': {k: len(v) for k,v in parts.items()}, 'targets': targets}
    (output/'manifest.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    # Set the view and cursor without starting playback unexpectedly.
    payload, code = transport('reaper.SetEditCurPos(0,false,false)\nreaper.Main_OnCommand(40295,0)\nreturn {ready=true}')
    if code:
        raise RuntimeError(str(payload))
    print(json.dumps(manifest), flush=True)


if __name__ == '__main__':
    main()

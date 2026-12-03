import React, { useMemo, useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, Input, NoticeBox, ProgressBar } from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftCardStyle, eftPanelStyle } from './efaTheme';

type WeaponModDef = {
  type_id: string;
  name: string;
  slot: string;
  conflicts_with: string[];
  conflict_reason: string;
  ergo_delta: number;
  recoil_delta: number;
  accuracy_delta: number;
};

type WeaponPreset = {
  id: number;
  preset_name: string;
  base_weapon_type: string;
  modules: string[];
};

type EfaWorkbenchData = {
  base_weapon: string;
  mods: WeaponModDef[];
  presets: WeaponPreset[];
  last_message: string | null;
  last_error: string | null;
};

export const EfaWorkbench = () => {
  const { act, data } = useBackend<EfaWorkbenchData>();
  const {
    base_weapon = 'АКСУ (база)',
    mods = [],
    presets = [],
    last_message,
    last_error,
  } = data;

  const [selectedMods, setSelectedMods] = useState<string[]>([]);
  const [presetName, setPresetName] = useState<string>('Рабочий АКСУ');

  const toggleMod = (typeId: string) => {
    setSelectedMods((prev) =>
      prev.includes(typeId)
        ? prev.filter((id) => id !== typeId)
        : [...prev, typeId],
    );
  };

  const preview = useMemo(() => {
    let ergo = 52;
    let recoil = 85;
    let accuracy = 60;
    const conflicts: string[] = [];
    for (const id of selectedMods) {
      const m = mods.find((x) => x.type_id === id);
      if (!m) continue;
      ergo += m.ergo_delta;
      recoil += m.recoil_delta;
      accuracy += m.accuracy_delta;
      for (const other of selectedMods) {
        if (other !== id && m.conflicts_with?.includes(other)) {
          if (!conflicts.includes(m.conflict_reason)) {
            conflicts.push(m.conflict_reason);
          }
        }
      }
    }
    return {
      ergo: Math.max(0, Math.min(100, ergo)),
      recoil: Math.max(10, Math.min(150, recoil)),
      accuracy: Math.max(0, Math.min(100, accuracy)),
      conflicts,
    };
  }, [selectedMods, mods]);

  return (
    <Window
      title={`EFA · Оружейный верстак (${base_weapon})`}
      width={660}
      height={600}
    >
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
      >
        {last_error && (
          <div style={{ marginBottom: '10px' }}>
            <NoticeBox danger>{last_error}</NoticeBox>
          </div>
        )}
        {!last_error && last_message && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.olive,
              color: EFT.olive,
            })}
          >
            {last_message}
          </div>
        )}

        {preview.conflicts.length > 0 && (
          <div style={{ marginBottom: '10px' }}>
            <NoticeBox danger>
              <b>Конфликт деталей:</b> {preview.conflicts.join(' ')}
            </NoticeBox>
          </div>
        )}

        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.gold,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '5px',
            }}
          >
            Модули для {base_weapon}
          </div>
          {mods.map((m) => {
            const active = selectedMods.includes(m.type_id);
            return (
              <div
                key={m.type_id}
                style={eftCardStyle(
                  active,
                  active ? EFT.gold : EFT.borderBright,
                  {
                    marginBottom: '6px',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                  },
                )}
              >
                <div>
                  <div style={{ marginBottom: '3px' }}>
                    <span
                      style={{
                        fontWeight: 700,
                        fontSize: '13px',
                        marginRight: '8px',
                      }}
                    >
                      {m.name}
                    </span>
                    <span style={eftBadgeStyle(EFT.info, EFT.bg)}>
                      {m.slot}
                    </span>
                  </div>
                  <div style={{ fontSize: '11px', color: EFT.textMuted }}>
                    Эргономика: {m.ergo_delta >= 0 ? '+' : ''}
                    {m.ergo_delta} · Отдача: {m.recoil_delta >= 0 ? '+' : ''}
                    {m.recoil_delta} · Точность:{' '}
                    {m.accuracy_delta >= 0 ? '+' : ''}
                    {m.accuracy_delta}
                  </div>
                </div>
                <Button
                  content={active ? 'Снять' : 'Установить'}
                  selected={active}
                  onClick={() => toggleMod(m.type_id)}
                />
              </div>
            );
          })}
        </div>

        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.textMuted,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '5px',
            }}
          >
            Характеристики (база → сборка)
          </div>
          <div style={{ marginBottom: '8px' }}>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Эргономика: 52 → <b style={{ color: EFT.gold }}>{preview.ergo}</b>
            </div>
            <ProgressBar value={preview.ergo} maxValue={100} color="good" />
          </div>
          <div style={{ marginBottom: '8px' }}>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Отдача (ниже — лучше): 85 →{' '}
              <b style={{ color: EFT.gold }}>{preview.recoil}</b>
            </div>
            <ProgressBar
              value={preview.recoil}
              maxValue={150}
              color={preview.recoil <= 75 ? 'good' : 'average'}
            />
          </div>
          <div>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Точность: 60 →{' '}
              <b style={{ color: EFT.gold }}>{preview.accuracy}</b>
            </div>
            <ProgressBar value={preview.accuracy} maxValue={100} color="good" />
          </div>
        </div>

        <div style={eftPanelStyle()}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.textMuted,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '5px',
            }}
          >
            Сохранённые пресеты
          </div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              marginBottom: '10px',
            }}
          >
            <div style={{ marginRight: '8px' }}>
              <Input
                value={presetName}
                width="260px"
                onInput={(_, val) => setPresetName(val)}
              />
            </div>
            <Button
              content="Сохранить сборку"
              color="good"
              disabled={preview.conflicts.length > 0}
              onClick={() =>
                act('save_preset', {
                  preset_name: presetName,
                  modules: selectedMods,
                })
              }
            />
          </div>
          {presets.length > 0 ? (
            <div>
              {presets.map((p) => (
                <Button
                  key={p.id}
                  content={`${p.preset_name} (${p.modules?.length || 0} мод.)`}
                  mr={0.5}
                  mb={0.5}
                  onClick={() => {
                    setPresetName(p.preset_name);
                    setSelectedMods(p.modules || []);
                  }}
                />
              ))}
            </div>
          ) : (
            <Box fontSize="11px" color={EFT.textDim}>
              Сохранённых сборок пока нет.
            </Box>
          )}
        </div>
      </Window.Content>
    </Window>
  );
};

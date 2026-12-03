import React, { useMemo, useState } from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Flex,
  Input,
  NoticeBox,
  ProgressBar,
  Section,
  Stack,
} from '../components';
import { Window } from '../layouts';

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
      if (!m) {
        continue;
      }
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
      width={640}
      height={580}
    >
      <Window.Content scrollable>
        <Stack vertical>
          {(last_error || last_message) && (
            <Stack.Item>
              {last_error ? (
                <NoticeBox danger>{last_error}</NoticeBox>
              ) : (
                <NoticeBox success>{last_message}</NoticeBox>
              )}
            </Stack.Item>
          )}

          {preview.conflicts.length > 0 && (
            <Stack.Item>
              <NoticeBox danger>
                <b>Конфликт деталей:</b> {preview.conflicts.join(' ')}
              </NoticeBox>
            </Stack.Item>
          )}

          <Stack.Item>
            <Section title="Модули (выберите совместимую конфигурацию)">
              <Stack vertical>
                {mods.map((m) => {
                  const active = selectedMods.includes(m.type_id);
                  return (
                    <Stack.Item key={m.type_id}>
                      <Flex
                        justify="space-between"
                        align="center"
                        p={0.75}
                        style={{
                          backgroundColor: active ? '#223344' : '#1a2028',
                          border: active
                            ? '1px solid #63b3ed'
                            : '1px solid #2d3748',
                          borderRadius: '4px',
                        }}
                      >
                        <Box>
                          <b>{m.name}</b> ({m.slot})
                          <Box fontSize="11px" color="#a0aec0">
                            Эргономика: {m.ergo_delta >= 0 ? '+' : ''}
                            {m.ergo_delta} · Отдача:{' '}
                            {m.recoil_delta >= 0 ? '+' : ''}
                            {m.recoil_delta} · Точность:{' '}
                            {m.accuracy_delta >= 0 ? '+' : ''}
                            {m.accuracy_delta}
                          </Box>
                        </Box>
                        <Button
                          content={active ? 'Снять' : 'Установить'}
                          selected={active}
                          onClick={() => toggleMod(m.type_id)}
                        />
                      </Flex>
                    </Stack.Item>
                  );
                })}
              </Stack>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Характеристики (до → после)">
              <Stack vertical>
                <Stack.Item>
                  <Box fontSize="12px">
                    Эргономика: 52 → <b>{preview.ergo}</b>
                  </Box>
                  <ProgressBar
                    value={preview.ergo}
                    maxValue={100}
                    color="good"
                  />
                </Stack.Item>
                <Stack.Item>
                  <Box fontSize="12px">
                    Отдача (ниже — лучше): 85 → <b>{preview.recoil}</b>
                  </Box>
                  <ProgressBar
                    value={preview.recoil}
                    maxValue={150}
                    color={preview.recoil <= 75 ? 'good' : 'average'}
                  />
                </Stack.Item>
                <Stack.Item>
                  <Box fontSize="12px">
                    Точность: 60 → <b>{preview.accuracy}</b>
                  </Box>
                  <ProgressBar
                    value={preview.accuracy}
                    maxValue={100}
                    color="good"
                  />
                </Stack.Item>
              </Stack>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Сохранённые сборки (пресеты)">
              <Flex gap={1} mb={1}>
                <Input
                  value={presetName}
                  width="240px"
                  onInput={(_, val) => setPresetName(val)}
                />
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
              </Flex>
              {presets.length > 0 ? (
                <Flex gap={0.5} wrap>
                  {presets.map((p) => (
                    <Button
                      key={p.id}
                      content={`${p.preset_name} (${p.modules?.length || 0} мод.)`}
                      onClick={() => {
                        setPresetName(p.preset_name);
                        setSelectedMods(p.modules || []);
                      }}
                    />
                  ))}
                </Flex>
              ) : (
                <Box fontSize="12px" color="#718096">
                  Сохранённых сборок пока нет.
                </Box>
              )}
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

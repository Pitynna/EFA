import { BooleanLike } from 'common/react';
import React, { useEffect } from 'react';

import { useBackend } from '../backend';
import { Box, Button, ProgressBar } from '../components';
import { Window } from '../layouts';
import {
  EFT,
  eftBadgeStyle,
  eftCardStyle,
  eftCategoryColor,
  eftCategoryLabel,
  eftPanelStyle,
} from './efaTheme';

type LootSlot = {
  index: number;
  revealed: BooleanLike;
  taken: BooleanLike;
  type_id: string;
  name: string;
  qty: number;
  grid_w: number;
  grid_h: number;
  category: string;
};

type RaidLootEntry = {
  name: string;
  qty: number;
  slot: string;
};

type EfaLootData = {
  container_name: string;
  revealed_count: number;
  total_count: number;
  slots: LootSlot[];
  has_back: BooleanLike;
  has_rig: BooleanLike;
  has_secure: BooleanLike;
  raid_loot: RaidLootEntry[];
};

const SLOT_LABELS: Record<string, string> = {
  back: 'Рюкзак',
  rig: 'Разгрузка',
  secure: 'Подсумок 2×2',
};

export const EfaLoot = () => {
  const { act, data } = useBackend<EfaLootData>();
  const {
    container_name = 'Контейнер',
    revealed_count = 0,
    total_count = 0,
    slots = [],
    has_back,
    has_rig,
    has_secure,
    raid_loot = [],
  } = data;

  const isSearching = revealed_count < total_count;

  // Gradual EFT-style search: automatically reveals 1 unsearched cell every 1.1s while open.
  // Items NEVER auto-transfer — the player manually chooses what to take and where to put it!
  useEffect(() => {
    if (!isSearching) return;
    const timer = setTimeout(() => {
      act('reveal_next');
    }, 1100);
    return () => clearTimeout(timer);
  }, [isSearching, revealed_count, act]);

  return (
    <Window title={`EFA · Обыск: ${container_name}`} width={680} height={460}>
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '10px' }}
      >
        <div style={{ display: 'flex', alignItems: 'flex-start' }}>
          {/* LEFT: Player Raid Loot Summary */}
          <div style={{ width: '250px', flexShrink: 0, marginRight: '12px' }}>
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
                Добыча в этом рейде ({raid_loot.length})
              </div>

              {raid_loot.length === 0 ? (
                <Box fontSize="11px" color={EFT.textDim}>
                  Пока пусто. Выберите найденные предметы справа, чтобы забрать
                  их вручную.
                </Box>
              ) : (
                raid_loot.map((item, idx) => (
                  <div
                    key={idx}
                    style={eftCardStyle(false, EFT.olive, {
                      marginBottom: '6px',
                      padding: '5px 8px',
                    })}
                  >
                    <div
                      style={{
                        fontSize: '12px',
                        fontWeight: 600,
                        color: EFT.text,
                      }}
                    >
                      {item.name} ×{item.qty}
                    </div>
                    <div style={{ fontSize: '10px', color: EFT.textMuted }}>
                      {SLOT_LABELS[item.slot] || item.slot}
                    </div>
                  </div>
                ))
              )}
            </div>
          </div>

          {/* RIGHT: Container Gradual Search & Manual Looting */}
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={eftPanelStyle()}>
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                  marginBottom: '8px',
                }}
              >
                <span
                  style={{
                    fontSize: '13px',
                    fontWeight: 700,
                    color: EFT.gold,
                  }}
                >
                  {container_name}
                </span>
                <span style={{ fontSize: '11px', color: EFT.textMuted }}>
                  Осмотрено: {revealed_count} / {total_count}
                </span>
              </div>

              <div style={{ marginBottom: '10px' }}>
                <ProgressBar
                  value={revealed_count}
                  maxValue={total_count || 1}
                  color={isSearching ? 'average' : 'good'}
                >
                  {isSearching
                    ? 'Идёт обыск контейнера… (закрытие окна сразу вернёт прицел)'
                    : 'Обыск завершён'}
                </ProgressBar>
              </div>

              {slots.map((slot) => {
                if (!slot.revealed) {
                  return (
                    <div
                      key={slot.index}
                      style={eftCardStyle(false, EFT.border, {
                        marginBottom: '7px',
                        opacity: 0.7,
                      })}
                    >
                      <div
                        style={{
                          display: 'flex',
                          justifyContent: 'space-between',
                          alignItems: 'center',
                        }}
                      >
                        <span
                          style={{
                            fontSize: '12px',
                            color: EFT.textDim,
                            fontWeight: 600,
                          }}
                        >
                          ??? · Неосмотренная ячейка
                        </span>
                        <span style={{ fontSize: '10px', color: EFT.textDim }}>
                          Поиск…
                        </span>
                      </div>
                    </div>
                  );
                }

                if (slot.taken) {
                  return (
                    <div
                      key={slot.index}
                      style={eftCardStyle(false, EFT.border, {
                        marginBottom: '7px',
                        opacity: 0.45,
                      })}
                    >
                      <span style={{ fontSize: '11px', color: EFT.textDim }}>
                        {slot.name} — забрано
                      </span>
                    </div>
                  );
                }

                const accent = eftCategoryColor(slot.category);
                return (
                  <div
                    key={slot.index}
                    style={eftCardStyle(false, accent, {
                      marginBottom: '7px',
                    })}
                  >
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        alignItems: 'center',
                        marginBottom: '6px',
                      }}
                    >
                      <div>
                        <span
                          style={{
                            fontSize: '13px',
                            fontWeight: 700,
                            color: EFT.text,
                            marginRight: '8px',
                          }}
                        >
                          {slot.name} ×{slot.qty}
                        </span>
                        <span style={eftBadgeStyle(accent, '#131820')}>
                          {eftCategoryLabel(slot.category)}
                        </span>
                      </div>
                      <span style={{ fontSize: '10px', color: EFT.textMuted }}>
                        {slot.grid_w}×{slot.grid_h}
                      </span>
                    </div>

                    <div>
                      <Button
                        content="В рюкзак"
                        disabled={!has_back}
                        mr={0.5}
                        onClick={() =>
                          act('take_slot', {
                            index: slot.index,
                            target_slot: 'back',
                          })
                        }
                      />
                      <Button
                        content="В разгрузку"
                        disabled={!has_rig}
                        mr={0.5}
                        onClick={() =>
                          act('take_slot', {
                            index: slot.index,
                            target_slot: 'rig',
                          })
                        }
                      />
                      <Button
                        content="В подсумок 2×2"
                        color="good"
                        disabled={!has_secure}
                        onClick={() =>
                          act('take_slot', {
                            index: slot.index,
                            target_slot: 'secure',
                          })
                        }
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        </div>
      </Window.Content>
    </Window>
  );
};

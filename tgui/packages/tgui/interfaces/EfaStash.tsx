import { BooleanLike } from 'common/react';
import React, { useEffect, useMemo, useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, NoticeBox } from '../components';
import { Window } from '../layouts';
import {
  EFT,
  eftBadgeStyle,
  eftCardStyle,
  eftCategoryColor,
  eftCategoryLabel,
  eftPanelStyle,
} from './efaTheme';

type EfaItem = {
  id: number;
  raid_loot_index?: number;
  type_id: string;
  name: string;
  category: string;
  base_w: number;
  base_h: number;
  w: number;
  h: number;
  inner_w: number;
  inner_h: number;
  is_container: BooleanLike;
  allow_nested_filled: BooleanLike;
  forbids_nested_containers: BooleanLike;
  locked_to_slot: BooleanLike;
  location_kind: 'stash' | 'equipped' | 'container';
  parent_item_id: number | null;
  equip_slot: string | null;
  grid_x: number | null;
  grid_y: number | null;
  rotated: BooleanLike;
  quantity: number;
  durability: number | null;
  max_durability: number | null;
  durability_label: string | null;
  flea_eligible: BooleanLike;
  in_raid: BooleanLike;
  is_raid_loot?: BooleanLike;
  accent_color: string;
  can_equip_back: BooleanLike;
  can_equip_rig: BooleanLike;
  can_equip_primary: BooleanLike;
  can_equip_armor: BooleanLike;
  children_count: number;
};

type EfaStashData = {
  mode?: 'shelter' | 'raid' | 'equipment';
  locker_name: string;
  loading: BooleanLike;
  load_error: string | null;
  busy: BooleanLike;
  mercenary_name: string;
  ckey: string;
  stash_width: number;
  stash_height: number;
  stash_version: number;
  rubles?: number;
  items: EfaItem[];
  quest_items?: string[];
  last_message: string | null;
  last_error: string | null;
};

const CELL_PX = 30;

const canFitInGrid = (
  items: EfaItem[],
  gridW: number,
  gridH: number,
  movingId: number,
  tx: number,
  ty: number,
  iw: number,
  ih: number,
): boolean => {
  if (tx < 0 || ty < 0 || tx + iw > gridW || ty + ih > gridH) {
    return false;
  }
  for (const other of items) {
    if (other.id === movingId) continue;
    if (other.grid_x === null || other.grid_y === null) continue;
    const separated =
      tx + iw <= other.grid_x ||
      other.grid_x + other.w <= tx ||
      ty + ih <= other.grid_y ||
      other.grid_y + other.h <= ty;
    if (!separated) return false;
  }
  return true;
};

type TacticalGridProps = {
  readonly width: number;
  readonly height: number;
  readonly items: EfaItem[];
  readonly selectedItem: EfaItem | null;
  readonly placeRotated: boolean;
  readonly readOnly?: boolean;
  readonly onSelectItem: (item: EfaItem) => void;
  readonly onOpenContainer: (item: EfaItem) => void;
  readonly onPlaceAt: (x: number, y: number) => void;
};

const TacticalGrid = ({
  width,
  height,
  items,
  selectedItem,
  placeRotated,
  readOnly = false,
  onSelectItem,
  onOpenContainer,
  onPlaceAt,
}: TacticalGridProps) => {
  const [hoverCell, setHoverCell] = useState<{ x: number; y: number } | null>(
    null,
  );

  const previewW = selectedItem
    ? placeRotated
      ? selectedItem.base_h
      : selectedItem.base_w
    : 0;
  const previewH = selectedItem
    ? placeRotated
      ? selectedItem.base_w
      : selectedItem.base_h
    : 0;
  const previewValid =
    !readOnly && selectedItem && hoverCell
      ? canFitInGrid(
          items,
          width,
          height,
          selectedItem.id,
          hoverCell.x,
          hoverCell.y,
          previewW,
          previewH,
        )
      : false;

  const cells = useMemo(() => {
    const out: { x: number; y: number }[] = [];
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        out.push({ x, y });
      }
    }
    return out;
  }, [width, height]);

  return (
    <div
      style={{
        position: 'relative',
        width: `${width * CELL_PX}px`,
        height: `${height * CELL_PX}px`,
        backgroundColor: EFT.gridCell,
        border: `1px solid ${EFT.borderBright}`,
        userSelect: 'none',
      }}
      onMouseLeave={() => setHoverCell(null)}
    >
      {cells.map((cell) => (
        <div
          key={`${cell.x}-${cell.y}`}
          onMouseEnter={() => setHoverCell(cell)}
          onClick={() => {
            if (!readOnly && selectedItem) {
              onPlaceAt(cell.x, cell.y);
            }
          }}
          style={{
            position: 'absolute',
            left: `${cell.x * CELL_PX}px`,
            top: `${cell.y * CELL_PX}px`,
            width: `${CELL_PX}px`,
            height: `${CELL_PX}px`,
            boxSizing: 'border-box',
            borderRight: `1px solid ${EFT.gridLine}`,
            borderBottom: `1px solid ${EFT.gridLine}`,
            cursor: !readOnly && selectedItem ? 'crosshair' : 'default',
          }}
        />
      ))}

      {!readOnly && selectedItem && hoverCell && (
        <div
          style={{
            position: 'absolute',
            left: `${hoverCell.x * CELL_PX}px`,
            top: `${hoverCell.y * CELL_PX}px`,
            width: `${previewW * CELL_PX}px`,
            height: `${previewH * CELL_PX}px`,
            backgroundColor: previewValid
              ? 'rgba(93, 141, 97, 0.30)'
              : 'rgba(201, 83, 83, 0.30)',
            border: previewValid
              ? `1px dashed ${EFT.olive}`
              : `1px dashed ${EFT.danger}`,
            pointerEvents: 'none',
            zIndex: 5,
            boxSizing: 'border-box',
          }}
        />
      )}

      {items.map((item) => {
        if (item.grid_x === null || item.grid_y === null) return null;
        const isSelected = selectedItem?.id === item.id;
        const accent = eftCategoryColor(item.category);
        const durPct =
          item.durability !== null && item.max_durability
            ? Math.max(
                0,
                Math.min(100, (item.durability / item.max_durability) * 100),
              )
            : null;
        return (
          <div
            key={item.id}
            title={`${item.name} (${item.w}×${item.h})`}
            onClick={(e) => {
              e.stopPropagation();
              onSelectItem(item);
            }}
            onDoubleClick={(e) => {
              e.stopPropagation();
              if (item.is_container) {
                onOpenContainer(item);
              }
            }}
            style={{
              position: 'absolute',
              left: `${item.grid_x * CELL_PX + 1}px`,
              top: `${item.grid_y * CELL_PX + 1}px`,
              width: `${item.w * CELL_PX - 2}px`,
              height: `${item.h * CELL_PX - 2}px`,
              backgroundColor: isSelected ? '#283446' : '#18202b',
              border: isSelected
                ? `1px solid ${EFT.gold}`
                : `1px solid ${EFT.borderBright}`,
              borderTop: `2px solid ${accent}`,
              boxSizing: 'border-box',
              padding: '2px 4px',
              overflow: 'hidden',
              cursor: 'pointer',
              zIndex: isSelected ? 4 : 2,
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'space-between',
            }}
          >
            <div
              style={{
                fontSize: '10px',
                fontWeight: 600,
                lineHeight: '11px',
                color: EFT.text,
                whiteSpace: 'nowrap',
                overflow: 'hidden',
                textOverflow: 'ellipsis',
              }}
            >
              {item.name}
            </div>
            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                fontSize: '9px',
                color: EFT.textMuted,
              }}
            >
              <span>
                {item.quantity > 1
                  ? `×${item.quantity}`
                  : item.is_container
                    ? `${item.children_count} шт`
                    : eftCategoryLabel(item.category)}
              </span>
              {!!item.flea_eligible && (
                <span style={{ color: EFT.gold, fontWeight: 700 }}>★</span>
              )}
              {durPct !== null && (
                <span style={{ color: EFT.text }}>
                  {Math.round(item.durability || 0)}
                </span>
              )}
            </div>
          </div>
        );
      })}
    </div>
  );
};

export const EfaStash = () => {
  const { act, data } = useBackend<EfaStashData>();
  const {
    mode = 'shelter',
    locker_name = 'Схрон и снаряжение',
    loading,
    load_error,
    busy,
    mercenary_name = 'Наёмник',
    stash_width = 12,
    stash_height = 50,
    rubles = 0,
    items = [],
    quest_items = [],
    last_error,
  } = data;

  const isShelter = mode === 'shelter';
  const isRaid = mode === 'raid';

  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [placeRotated, setPlaceRotated] = useState<boolean>(false);
  const [openContainerId, setOpenContainerId] = useState<number | null>(null);

  const selectedItem = useMemo(
    () => items.find((i) => i.id === selectedId) || null,
    [items, selectedId],
  );

  const primaryItem = useMemo(
    () =>
      items.find(
        (i) => i.location_kind === 'equipped' && i.equip_slot === 'primary',
      ) || null,
    [items],
  );
  const armorItem = useMemo(
    () =>
      items.find(
        (i) => i.location_kind === 'equipped' && i.equip_slot === 'armor',
      ) || null,
    [items],
  );
  const rigItem = useMemo(
    () =>
      items.find(
        (i) => i.location_kind === 'equipped' && i.equip_slot === 'rig',
      ) || null,
    [items],
  );
  const backItem = useMemo(
    () =>
      items.find(
        (i) => i.location_kind === 'equipped' && i.equip_slot === 'back',
      ) || null,
    [items],
  );
  const secureItem = useMemo(
    () =>
      items.find(
        (i) => i.location_kind === 'equipped' && i.equip_slot === 'secure',
      ) || null,
    [items],
  );

  const openContainer = useMemo(() => {
    const explicit = items.find((i) => i.id === openContainerId);
    if (explicit) return explicit;
    return backItem || rigItem || secureItem || null;
  }, [items, openContainerId, backItem, rigItem, secureItem]);

  const stashItems = useMemo(
    () => items.filter((i) => i.location_kind === 'stash'),
    [items],
  );

  const openContainerItems = useMemo(
    () =>
      openContainer
        ? items.filter(
            (i) =>
              i.location_kind === 'container' &&
              i.parent_item_id === openContainer.id,
          )
        : [],
    [items, openContainer],
  );

  useEffect(() => {
    if (selectedId !== null && !items.some((i) => i.id === selectedId)) {
      setSelectedId(null);
    }
  }, [items, selectedId]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'r' || e.key === 'R' || e.key === 'к' || e.key === 'К') {
        e.preventDefault();
        e.stopPropagation();
        if (selectedItem) {
          setPlaceRotated((prev) => !prev);
        }
      } else if (e.key === 'Escape') {
        setSelectedId(null);
      }
    };
    window.addEventListener('keydown', onKeyDown, true);
    return () => window.removeEventListener('keydown', onKeyDown, true);
  }, [selectedItem]);

  const handleSelectItem = (item: EfaItem) => {
    if (selectedId === item.id) {
      setSelectedId(null);
      return;
    }
    setSelectedId(item.id);
    setPlaceRotated(!!item.rotated);
  };

  const renderEquipSlot = (
    label: string,
    slotKey: string,
    item: EfaItem | null,
    canDropSelected: boolean,
  ) => {
    const isSel = item && selectedId === item.id;
    return (
      <div
        style={eftCardStyle(
          !!isSel,
          item ? eftCategoryColor(item.category) : EFT.border,
          { marginBottom: '7px' },
        )}
      >
        <div
          style={{
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
            marginBottom: '4px',
          }}
        >
          <span
            style={{
              fontSize: '10px',
              fontWeight: 700,
              letterSpacing: '0.6px',
              color: EFT.gold,
              textTransform: 'uppercase',
            }}
          >
            {label}
          </span>
          {item && (
            <span style={{ fontSize: '10px', color: EFT.textMuted }}>
              {item.w}×{item.h}
            </span>
          )}
        </div>

        {item ? (
          <div>
            <div
              style={{
                fontSize: '12px',
                fontWeight: 600,
                color: EFT.text,
                marginBottom: '6px',
              }}
            >
              {item.name}
              {!!item.is_container && (
                <span
                  style={{
                    color: EFT.textMuted,
                    fontSize: '11px',
                    marginLeft: '6px',
                  }}
                >
                  ({item.children_count} шт.)
                </span>
              )}
            </div>
            <div>
              {!!item.is_container && (
                <Button
                  content={
                    openContainer?.id === item.id ? 'Открыт' : 'Открыть сетку'
                  }
                  selected={openContainer?.id === item.id}
                  mr={0.5}
                  onClick={() => setOpenContainerId(item.id)}
                />
              )}
              {isShelter && !item.locked_to_slot && (
                <>
                  <Button
                    content="Выбрать"
                    selected={!!isSel}
                    mr={0.5}
                    onClick={() => handleSelectItem(item)}
                  />
                  <Button
                    content="В схрон"
                    disabled={!!busy}
                    onClick={() => {
                      act('move_to_stash', { item_id: item.id, auto: 1 });
                      setSelectedId(null);
                    }}
                  />
                </>
              )}
            </div>
          </div>
        ) : (
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
            }}
          >
            <span style={{ fontSize: '11px', color: EFT.textDim }}>
              Слот свободен
            </span>
            {isShelter && canDropSelected && selectedItem && (
              <Button
                content="Надеть / Взять"
                color="good"
                disabled={!!busy}
                onClick={() => {
                  act('equip_item', {
                    item_id: selectedItem.id,
                    slot: slotKey,
                  });
                  setSelectedId(null);
                }}
              />
            )}
          </div>
        )}
      </div>
    );
  };

  const windowW = isShelter ? 940 : 760;
  const windowH = isShelter ? 700 : 620;

  return (
    <Window
      title={isShelter ? `EFA · ${locker_name}` : `EFA · ${locker_name}`}
      width={windowW}
      height={windowH}
    >
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '10px' }}
      >
        {!!loading && (
          <NoticeBox>Загрузка снаряжения и схрона из базы данных…</NoticeBox>
        )}

        {load_error && (
          <div style={eftPanelStyle({ marginBottom: '10px' })}>
            <NoticeBox danger>{load_error}</NoticeBox>
            <Button
              content="Попробовать ещё раз"
              onClick={() => act('retry_load')}
            />
          </div>
        )}

        {last_error && (
          <div style={{ marginBottom: '8px' }}>
            <NoticeBox danger>
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                }}
              >
                <span>{last_error}</span>
                <Button
                  icon="times"
                  color="transparent"
                  onClick={() => act('clear_notice')}
                />
              </div>
            </NoticeBox>
          </div>
        )}

        {/* Top Tactical Header */}
        <div
          style={eftPanelStyle({
            marginBottom: '10px',
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
          })}
        >
          <div>
            <span
              style={{
                fontSize: '14px',
                fontWeight: 700,
                color: EFT.text,
                marginRight: '10px',
              }}
            >
              {mercenary_name}
            </span>
            <span
              style={eftBadgeStyle(
                isRaid ? EFT.olive : EFT.gold,
                isRaid ? EFT.oliveBg : EFT.goldBg,
              )}
            >
              {isRaid ? 'В РЕЙДЕ' : 'УБЕЖИЩЕ'}
            </span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center' }}>
            <span
              style={{
                fontSize: '13px',
                fontWeight: 700,
                color: EFT.gold,
                marginRight: '10px',
              }}
            >
              {rubles.toLocaleString('ru-RU')} ₽
            </span>
            {isShelter && (
              <Button
                content="Обновить"
                disabled={!!busy}
                onClick={() => act('retry_load')}
              />
            )}
          </div>
        </div>

        {/* Selected Item Action Bar */}
        {selectedItem && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.gold,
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
                    color: EFT.gold,
                    marginRight: '10px',
                  }}
                >
                  {selectedItem.name}
                </span>
                <span
                  style={eftBadgeStyle(
                    eftCategoryColor(selectedItem.category),
                    '#19202a',
                  )}
                >
                  {eftCategoryLabel(selectedItem.category)}
                </span>
                <span
                  style={{
                    fontSize: '11px',
                    color: EFT.textMuted,
                    marginRight: '12px',
                  }}
                >
                  Размер: {selectedItem.base_w}×{selectedItem.base_h}
                  {placeRotated ? ' (повёрнут)' : ''}
                </span>
                {selectedItem.durability !== null &&
                  selectedItem.max_durability !== null && (
                    <span
                      style={{
                        fontSize: '11px',
                        color: EFT.text,
                        marginRight: '12px',
                      }}
                    >
                      {selectedItem.durability_label || 'Прочность'}:{' '}
                      <b>
                        {Math.round(selectedItem.durability)} /{' '}
                        {Math.round(selectedItem.max_durability)}
                      </b>
                    </span>
                  )}
                <span
                  style={{
                    fontSize: '11px',
                    color: selectedItem.flea_eligible ? EFT.gold : EFT.textDim,
                  }}
                >
                  {selectedItem.flea_eligible
                    ? '★ Допущено на барахолку'
                    : 'Без права барахолки'}
                </span>
              </div>
              <Button
                content="Отмена (Esc)"
                onClick={() => setSelectedId(null)}
              />
            </div>

            <div>
              {isShelter && (
                <>
                  <Button
                    content="Повернуть (R)"
                    selected={placeRotated}
                    mr={0.5}
                    onClick={() => setPlaceRotated((p) => !p)}
                  />
                  {selectedItem.location_kind !== 'equipped' &&
                    selectedItem.base_w !== selectedItem.base_h && (
                      <Button
                        content="Повернуть на месте"
                        mr={0.5}
                        disabled={!!busy}
                        onClick={() =>
                          act('rotate_item', { item_id: selectedItem.id })
                        }
                      />
                    )}
                  {!!selectedItem.can_equip_primary &&
                    selectedItem.equip_slot !== 'primary' && (
                      <Button
                        content="Взять в руки (Основное)"
                        color="good"
                        mr={0.5}
                        disabled={!!busy}
                        onClick={() => {
                          act('equip_item', {
                            item_id: selectedItem.id,
                            slot: 'primary',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                  {!!selectedItem.can_equip_armor &&
                    selectedItem.equip_slot !== 'armor' && (
                      <Button
                        content="Надеть бронежилет"
                        color="good"
                        mr={0.5}
                        disabled={!!busy}
                        onClick={() => {
                          act('equip_item', {
                            item_id: selectedItem.id,
                            slot: 'armor',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                  {!!selectedItem.can_equip_back &&
                    selectedItem.equip_slot !== 'back' && (
                      <Button
                        content="Надеть рюкзак"
                        color="good"
                        mr={0.5}
                        disabled={!!busy}
                        onClick={() => {
                          act('equip_item', {
                            item_id: selectedItem.id,
                            slot: 'back',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                  {!!selectedItem.can_equip_rig &&
                    selectedItem.equip_slot !== 'rig' && (
                      <Button
                        content="Надеть разгрузку"
                        color="good"
                        mr={0.5}
                        disabled={!!busy}
                        onClick={() => {
                          act('equip_item', {
                            item_id: selectedItem.id,
                            slot: 'rig',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                  {!!selectedItem.is_container && (
                    <Button
                      content="Открыть содержимое"
                      mr={0.5}
                      onClick={() => setOpenContainerId(selectedItem.id)}
                    />
                  )}
                </>
              )}

              {isRaid &&
                !!selectedItem.is_raid_loot &&
                selectedItem.raid_loot_index && (
                  <>
                    {backItem && (
                      <Button
                        content="В рюкзак"
                        mr={0.5}
                        onClick={() => {
                          act('move_raid_loot_slot', {
                            raid_loot_index: selectedItem.raid_loot_index,
                            target_slot: 'back',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                    {rigItem && (
                      <Button
                        content="В разгрузку"
                        mr={0.5}
                        onClick={() => {
                          act('move_raid_loot_slot', {
                            raid_loot_index: selectedItem.raid_loot_index,
                            target_slot: 'rig',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                    {secureItem && (
                      <Button
                        content="В подсумок 2×2"
                        color="good"
                        mr={0.5}
                        onClick={() => {
                          act('move_raid_loot_slot', {
                            raid_loot_index: selectedItem.raid_loot_index,
                            target_slot: 'secure',
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                    <Button
                      content="Выбросить на землю"
                      color="bad"
                      onClick={() => {
                        act('drop_raid_loot', {
                          raid_loot_index: selectedItem.raid_loot_index,
                        });
                        setSelectedId(null);
                      }}
                    />
                  </>
                )}
            </div>
          </div>
        )}

        {/* Main Two-Column EFT Layout */}
        <div style={{ display: 'flex', alignItems: 'flex-start' }}>
          {/* LEFT COLUMN: EFT Equipment Paperdoll + Opened Container Grid */}
          <div style={{ width: '320px', flexShrink: 0, marginRight: '12px' }}>
            <div style={eftPanelStyle({ marginBottom: '10px' })}>
              <div
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  letterSpacing: '0.8px',
                  color: EFT.textMuted,
                  textTransform: 'uppercase',
                  marginBottom: '8px',
                  borderBottom: `1px solid ${EFT.border}`,
                  paddingBottom: '5px',
                }}
              >
                Экипировка наёмника
              </div>

              {renderEquipSlot(
                'Основное оружие (В руках)',
                'primary',
                primaryItem,
                !!selectedItem?.can_equip_primary,
              )}
              {renderEquipSlot(
                'Бронежилет',
                'armor',
                armorItem,
                !!selectedItem?.can_equip_armor,
              )}
              {renderEquipSlot(
                'Разгрузка',
                'rig',
                rigItem,
                !!selectedItem?.can_equip_rig,
              )}
              {renderEquipSlot(
                'Рюкзак',
                'back',
                backItem,
                !!selectedItem?.can_equip_back,
              )}
              {renderEquipSlot(
                'Защищённый контейнер (2×2)',
                'secure',
                secureItem,
                false,
              )}
            </div>

            {isRaid && (
              <div style={eftPanelStyle()}>
                <div
                  style={{
                    fontSize: '11px',
                    fontWeight: 700,
                    letterSpacing: '0.8px',
                    color: EFT.gold,
                    textTransform: 'uppercase',
                    marginBottom: '6px',
                  }}
                >
                  Квестовый инвентарь рейда
                </div>
                {quest_items.length === 0 ? (
                  <Box fontSize="11px" color={EFT.textDim}>
                    Квестовых предметов пока нет.
                  </Box>
                ) : (
                  quest_items.map((qn, idx) => (
                    <div
                      key={idx}
                      style={{
                        fontSize: '12px',
                        color: EFT.text,
                        padding: '3px 0',
                      }}
                    >
                      • {qn}
                    </div>
                  ))
                )}
              </div>
            )}
          </div>

          {/* RIGHT COLUMN: In Shelter -> Container + Unified Stash; In Raid -> Active Container Grids */}
          <div style={{ flex: 1, minWidth: 0 }}>
            {openContainer && (
              <div style={eftPanelStyle({ marginBottom: '10px' })}>
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    marginBottom: '8px',
                    borderBottom: `1px solid ${EFT.border}`,
                    paddingBottom: '5px',
                  }}
                >
                  <span
                    style={{
                      fontSize: '12px',
                      fontWeight: 700,
                      color: EFT.gold,
                    }}
                  >
                    {openContainer.name} ({openContainer.inner_w}×
                    {openContainer.inner_h})
                  </span>
                  {isShelter &&
                    selectedItem &&
                    selectedItem.id !== openContainer.id && (
                      <Button
                        content="Положить сюда"
                        color="good"
                        disabled={!!busy}
                        onClick={() => {
                          act('move_to_container', {
                            item_id: selectedItem.id,
                            parent_item_id: openContainer.id,
                            auto: 1,
                          });
                          setSelectedId(null);
                        }}
                      />
                    )}
                </div>

                <TacticalGrid
                  width={openContainer.inner_w}
                  height={openContainer.inner_h}
                  items={openContainerItems}
                  selectedItem={selectedItem}
                  placeRotated={placeRotated}
                  readOnly={!isShelter}
                  onSelectItem={handleSelectItem}
                  onOpenContainer={(it) => setOpenContainerId(it.id)}
                  onPlaceAt={(x, y) => {
                    if (!selectedItem || !openContainer || !isShelter) return;
                    act('move_to_container', {
                      item_id: selectedItem.id,
                      parent_item_id: openContainer.id,
                      x,
                      y,
                      rotated: placeRotated ? 1 : 0,
                    });
                    setSelectedId(null);
                  }}
                />
              </div>
            )}

            {isShelter && (
              <div style={eftPanelStyle()}>
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    marginBottom: '8px',
                    borderBottom: `1px solid ${EFT.border}`,
                    paddingBottom: '5px',
                  }}
                >
                  <span
                    style={{
                      fontSize: '11px',
                      fontWeight: 700,
                      letterSpacing: '0.8px',
                      color: EFT.textMuted,
                      textTransform: 'uppercase',
                    }}
                  >
                    Единый схрон ({stash_width}×{stash_height})
                  </span>
                  <span style={{ fontSize: '10px', color: EFT.textDim }}>
                    Клик — выбрать · R — повернуть · 2×клик — открыть контейнер
                  </span>
                </div>

                <div style={{ maxHeight: '390px', overflowY: 'auto' }}>
                  <TacticalGrid
                    width={stash_width}
                    height={Math.min(stash_height, 26)}
                    items={stashItems}
                    selectedItem={selectedItem}
                    placeRotated={placeRotated}
                    onSelectItem={handleSelectItem}
                    onOpenContainer={(it) => setOpenContainerId(it.id)}
                    onPlaceAt={(x, y) => {
                      if (!selectedItem) return;
                      act('move_to_stash', {
                        item_id: selectedItem.id,
                        x,
                        y,
                        rotated: placeRotated ? 1 : 0,
                      });
                      setSelectedId(null);
                    }}
                  />
                </div>
              </div>
            )}
          </div>
        </div>
      </Window.Content>
    </Window>
  );
};

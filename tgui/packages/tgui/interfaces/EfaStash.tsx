import { BooleanLike } from 'common/react';
import React, { useEffect, useMemo, useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, Flex, NoticeBox, Section, Stack } from '../components';
import { Window } from '../layouts';

type EfaItem = {
  id: number;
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
  accent_color: string;
  can_equip_back: BooleanLike;
  can_equip_rig: BooleanLike;
  children_count: number;
};

type EfaStashData = {
  locker_name: string;
  loading: BooleanLike;
  load_error: string | null;
  busy: BooleanLike;
  mercenary_name: string;
  ckey: string;
  stash_width: number;
  stash_height: number;
  stash_version: number;
  items: EfaItem[];
  last_message: string | null;
  last_error: string | null;
};

const STASH_CELL = 36;
const CONTAINER_CELL = 52;

const canPlacePreview = (
  existing: EfaItem[],
  gridW: number,
  gridH: number,
  movingId: number,
  tx: number,
  ty: number,
  w: number,
  h: number,
): boolean => {
  if (tx < 0 || ty < 0 || tx + w > gridW || ty + h > gridH) {
    return false;
  }
  for (const other of existing) {
    if (other.id === movingId) {
      continue;
    }
    if (other.grid_x === null || other.grid_y === null) {
      continue;
    }
    const separated =
      tx + w <= other.grid_x ||
      other.grid_x + other.w <= tx ||
      ty + h <= other.grid_y ||
      other.grid_y + other.h <= ty;
    if (!separated) {
      return false;
    }
  }
  return true;
};

const formatBadge = (item: EfaItem): string | null => {
  if (item.durability !== null && item.max_durability !== null) {
    return `${Math.round(item.durability)}/${Math.round(item.max_durability)}`;
  }
  if (item.quantity > 1) {
    return `×${item.quantity}`;
  }
  return null;
};

interface GridViewProps {
  readonly width: number;
  readonly height: number;
  readonly cellSize: number;
  readonly items: EfaItem[];
  readonly selectedItem: EfaItem | null;
  readonly placeRotated: boolean;
  readonly onSelectItem: (item: EfaItem) => void;
  readonly onOpenContainer: (item: EfaItem) => void;
  readonly onPlaceAt: (x: number, y: number) => void;
}

const GridView = ({
  width,
  height,
  cellSize,
  items,
  selectedItem,
  placeRotated,
  onSelectItem,
  onOpenContainer,
  onPlaceAt,
}: GridViewProps) => {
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
    selectedItem && hoverCell
      ? canPlacePreview(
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

  const getCellFromEvent = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const x = Math.floor((e.clientX - rect.left) / cellSize);
    const y = Math.floor((e.clientY - rect.top) / cellSize);
    if (x < 0 || y < 0 || x >= width || y >= height) {
      return null;
    }
    return { x, y };
  };

  return (
    <div
      style={{
        position: 'relative',
        width: `${width * cellSize}px`,
        height: `${height * cellSize}px`,
        backgroundColor: '#161a1f',
        backgroundImage:
          'linear-gradient(to right, rgba(255,255,255,0.08) 1px, transparent 1px), linear-gradient(to bottom, rgba(255,255,255,0.08) 1px, transparent 1px)',
        backgroundSize: `${cellSize}px ${cellSize}px`,
        border: '1px solid #3a4654',
        cursor: selectedItem ? 'crosshair' : 'default',
        userSelect: 'none',
      }}
      onMouseMove={(e) => {
        if (!selectedItem) {
          if (hoverCell) {
            setHoverCell(null);
          }
          return;
        }
        const cell = getCellFromEvent(e);
        if (
          cell &&
          (!hoverCell || hoverCell.x !== cell.x || hoverCell.y !== cell.y)
        ) {
          setHoverCell(cell);
        }
      }}
      onMouseLeave={() => setHoverCell(null)}
      onClick={(e) => {
        if (!selectedItem) {
          return;
        }
        const cell = getCellFromEvent(e);
        if (cell) {
          onPlaceAt(cell.x, cell.y);
        }
      }}
    >
      {selectedItem && hoverCell && (
        <div
          style={{
            position: 'absolute',
            left: `${hoverCell.x * cellSize}px`,
            top: `${hoverCell.y * cellSize}px`,
            width: `${Math.min(previewW, width - hoverCell.x) * cellSize}px`,
            height: `${Math.min(previewH, height - hoverCell.y) * cellSize}px`,
            backgroundColor: previewValid
              ? 'rgba(72, 187, 120, 0.28)'
              : 'rgba(245, 101, 101, 0.32)',
            border: previewValid ? '2px dashed #68d391' : '2px dashed #fc8181',
            pointerEvents: 'none',
            zIndex: 5,
            boxSizing: 'border-box',
          }}
        />
      )}

      {items.map((item) => {
        if (item.grid_x === null || item.grid_y === null) {
          return null;
        }
        const isSelected = selectedItem?.id === item.id;
        const badge = formatBadge(item);
        return (
          <div
            key={item.id}
            title={`${item.name} (#${item.id}, ${item.w}×${item.h})`}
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
              left: `${item.grid_x * cellSize + 1}px`,
              top: `${item.grid_y * cellSize + 1}px`,
              width: `${item.w * cellSize - 2}px`,
              height: `${item.h * cellSize - 2}px`,
              backgroundColor: item.accent_color || '#4a6572',
              border: isSelected
                ? '2px solid #f6e05e'
                : '1px solid rgba(255,255,255,0.35)',
              borderRadius: '3px',
              padding: '3px 4px',
              boxSizing: 'border-box',
              overflow: 'hidden',
              cursor: 'pointer',
              zIndex: isSelected ? 4 : 2,
              display: 'flex',
              flexDirection: 'column',
              justifyContent: 'space-between',
              boxShadow: isSelected
                ? '0 0 8px rgba(246, 224, 94, 0.55)'
                : 'inset 0 0 0 1px rgba(0,0,0,0.25)',
            }}
          >
            <div
              style={{
                fontSize: cellSize >= 48 ? '11px' : '10px',
                fontWeight: 700,
                lineHeight: 1.15,
                color: '#ffffff',
                textShadow: '0 1px 2px rgba(0,0,0,0.8)',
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
                fontSize: '10px',
                color: '#e2e8f0',
                textShadow: '0 1px 1px rgba(0,0,0,0.85)',
              }}
            >
              <span>
                {item.is_container
                  ? `Внутри: ${item.children_count}`
                  : `#${item.id}`}
              </span>
              {badge && (
                <span
                  style={{
                    backgroundColor: 'rgba(0,0,0,0.45)',
                    padding: '0 3px',
                    borderRadius: '2px',
                    fontWeight: 700,
                  }}
                >
                  {badge}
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
    locker_name,
    loading,
    load_error,
    busy,
    mercenary_name,
    stash_width,
    stash_height,
    stash_version,
    items = [],
    last_message,
    last_error,
  } = data;

  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [openContainerId, setOpenContainerId] = useState<number | null>(null);
  const [placeRotated, setPlaceRotated] = useState<boolean>(false);

  const itemsById = useMemo(() => {
    const map: Record<number, EfaItem> = {};
    for (const item of items) {
      map[item.id] = item;
    }
    return map;
  }, [items]);

  const selectedItem =
    selectedId !== null ? itemsById[selectedId] || null : null;
  const openContainer =
    openContainerId !== null ? itemsById[openContainerId] || null : null;

  const stashItems = useMemo(
    () => items.filter((item) => item.location_kind === 'stash'),
    [items],
  );

  const equippedBack = useMemo(
    () =>
      items.find(
        (item) =>
          item.location_kind === 'equipped' && item.equip_slot === 'back',
      ) || null,
    [items],
  );

  const equippedRig = useMemo(
    () =>
      items.find(
        (item) =>
          item.location_kind === 'equipped' && item.equip_slot === 'rig',
      ) || null,
    [items],
  );

  const equippedSecure = useMemo(
    () =>
      items.find(
        (item) =>
          item.location_kind === 'equipped' && item.equip_slot === 'secure',
      ) || null,
    [items],
  );

  const openContainerChildren = useMemo(() => {
    if (!openContainer) {
      return [];
    }
    return items.filter(
      (item) =>
        item.location_kind === 'container' &&
        item.parent_item_id === openContainer.id,
    );
  }, [items, openContainer]);

  // Press R to toggle placement orientation when an item is selected.
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'r' || e.key === 'R' || e.key === 'к' || e.key === 'К') {
        if (selectedItem) {
          setPlaceRotated((prev) => !prev);
        }
      } else if (e.key === 'Escape') {
        setSelectedId(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selectedItem]);

  const selectItem = (item: EfaItem) => {
    setSelectedId(item.id);
    setPlaceRotated(!!item.rotated);
  };

  const openContainerItem = (item: EfaItem) => {
    if (item.is_container) {
      setOpenContainerId(item.id);
    }
  };

  const renderEquipSlot = (
    slotTitle: string,
    slotKey: 'back' | 'rig' | 'secure',
    item: EfaItem | null,
  ) => {
    const isSelected = !!item && selectedItem?.id === item.id;
    const canEquipSelected =
      !item &&
      !!selectedItem &&
      ((slotKey === 'back' && !!selectedItem.can_equip_back) ||
        (slotKey === 'rig' && !!selectedItem.can_equip_rig));

    return (
      <Box
        p={1}
        mb={1}
        style={{
          backgroundColor: isSelected ? '#2b3947' : '#1b2028',
          border: isSelected ? '1px solid #f6e05e' : '1px solid #35414f',
          borderRadius: '4px',
        }}
      >
        <Flex justify="space-between" align="center" mb={0.5}>
          <Box bold color="#a0aec0" fontSize="12px">
            {slotTitle}
          </Box>
          {item && (
            <Box color="#718096" fontSize="11px">
              #{item.id} · {item.base_w}×{item.base_h}
            </Box>
          )}
        </Flex>
        {item ? (
          <Stack vertical>
            <Stack.Item>
              <Box
                bold
                color="#ffffff"
                style={{ cursor: 'pointer' }}
                onClick={() => selectItem(item)}
              >
                {item.name}
                {item.is_container ? ` (внутри: ${item.children_count})` : ''}
              </Box>
            </Stack.Item>
            <Stack.Item>
              <Flex gap={0.5}>
                <Button
                  content="Выбрать"
                  selected={isSelected}
                  onClick={() => selectItem(item)}
                />
                {!!item.is_container && (
                  <Button
                    content="Открыть"
                    selected={openContainer?.id === item.id}
                    onClick={() => openContainerItem(item)}
                  />
                )}
                {!item.locked_to_slot && (
                  <Button
                    content="В шкаф"
                    disabled={!!busy}
                    onClick={() =>
                      act('move_to_stash', { item_id: item.id, auto: 1 })
                    }
                  />
                )}
              </Flex>
            </Stack.Item>
          </Stack>
        ) : (
          <Flex justify="space-between" align="center">
            <Box color="#718096" fontSize="12px">
              Слот пуст
            </Box>
            {canEquipSelected && selectedItem && (
              <Button
                content="Надеть выбранный"
                color="good"
                disabled={!!busy}
                onClick={() =>
                  act('equip_item', {
                    item_id: selectedItem.id,
                    slot: slotKey,
                  })
                }
              />
            )}
          </Flex>
        )}
      </Box>
    );
  };

  const renderBody = () => {
    if (loading) {
      return (
        <Section fill>
          <Box p={3} textAlign="center" fontSize="16px">
            Загрузка схрона…
          </Box>
        </Section>
      );
    }

    if (load_error) {
      return (
        <Section fill title="Ошибка загрузки схрона">
          <NoticeBox danger>{load_error}</NoticeBox>
          <Box mb={2} color="#cbd5e0">
            Сохранённые вещи остаются на месте. Проверьте доступность базы
            данных и повторите попытку.
          </Box>
          <Button
            content="Попробовать ещё раз"
            color="good"
            onClick={() => act('retry_load')}
          />
        </Section>
      );
    }

    const containerParent =
      openContainer && openContainer.parent_item_id
        ? itemsById[openContainer.parent_item_id] || null
        : null;

    return (
      <Stack vertical fill>
        {(last_error || last_message) && (
          <Stack.Item>
            {last_error ? (
              <NoticeBox danger>
                <Flex justify="space-between" align="center">
                  <span>{last_error}</span>
                  <Button
                    icon="times"
                    compact
                    onClick={() => act('clear_notice')}
                  />
                </Flex>
              </NoticeBox>
            ) : (
              <NoticeBox success>
                <Flex justify="space-between" align="center">
                  <span>{last_message}</span>
                  <Button
                    icon="times"
                    compact
                    onClick={() => act('clear_notice')}
                  />
                </Flex>
              </NoticeBox>
            )}
          </Stack.Item>
        )}

        <Stack.Item>
          <Section
            title={
              selectedItem
                ? `Выбран: ${selectedItem.name} (#${selectedItem.id})`
                : 'Управление предметом'
            }
            buttons={
              selectedItem && (
                <Button
                  content="Снять выделение"
                  onClick={() => setSelectedId(null)}
                />
              )
            }
          >
            {selectedItem ? (
              <Stack vertical>
                <Stack.Item>
                  <Flex gap={1} wrap align="center">
                    <Box color="#cbd5e0" fontSize="12px">
                      Размер:{' '}
                      <b>
                        {selectedItem.w}×{selectedItem.h}
                      </b>
                      {selectedItem.rotated ? ' (повёрнут)' : ''}
                    </Box>
                    {selectedItem.durability !== null &&
                      selectedItem.max_durability !== null && (
                        <Box color="#feb2b2" fontSize="12px">
                          {selectedItem.durability_label || 'Состояние'}:{' '}
                          <b>
                            {Math.round(selectedItem.durability)} /{' '}
                            {Math.round(selectedItem.max_durability)}
                          </b>
                        </Box>
                      )}
                    {selectedItem.quantity > 1 && (
                      <Box color="#bee3f8" fontSize="12px">
                        Кол-во: <b>{selectedItem.quantity}</b>
                      </Box>
                    )}
                    <Box
                      color={selectedItem.flea_eligible ? '#9ae6b4' : '#a0aec0'}
                      fontSize="12px"
                    >
                      {selectedItem.flea_eligible
                        ? 'Найден в рейде (барахолка)'
                        : 'Без барахолки'}
                    </Box>
                    <Box color="#a0aec0" fontSize="12px">
                      При переносе:{' '}
                      <b>
                        {placeRotated
                          ? `${selectedItem.base_h}×${selectedItem.base_w} (повёрнут)`
                          : `${selectedItem.base_w}×${selectedItem.base_h}`}
                      </b>
                    </Box>
                  </Flex>
                </Stack.Item>
                <Stack.Item>
                  <Flex gap={0.5} wrap>
                    <Button
                      content="Повернуть при переносе (R)"
                      selected={placeRotated}
                      onClick={() => setPlaceRotated((prev) => !prev)}
                    />
                    {selectedItem.location_kind !== 'equipped' && (
                      <Button
                        content="Повернуть на месте"
                        disabled={!!busy}
                        onClick={() =>
                          act('rotate_item', { item_id: selectedItem.id })
                        }
                      />
                    )}
                    {!!selectedItem.is_container && (
                      <Button
                        content="Открыть контейнер"
                        selected={openContainer?.id === selectedItem.id}
                        onClick={() => openContainerItem(selectedItem)}
                      />
                    )}
                    {!!selectedItem.can_equip_back &&
                      !(
                        selectedItem.location_kind === 'equipped' &&
                        selectedItem.equip_slot === 'back'
                      ) && (
                        <Button
                          content="Надеть на спину"
                          disabled={!!busy}
                          onClick={() =>
                            act('equip_item', {
                              item_id: selectedItem.id,
                              slot: 'back',
                            })
                          }
                        />
                      )}
                    {!!selectedItem.can_equip_rig &&
                      !(
                        selectedItem.location_kind === 'equipped' &&
                        selectedItem.equip_slot === 'rig'
                      ) && (
                        <Button
                          content="Надеть разгрузку"
                          disabled={!!busy}
                          onClick={() =>
                            act('equip_item', {
                              item_id: selectedItem.id,
                              slot: 'rig',
                            })
                          }
                        />
                      )}
                    {selectedItem.location_kind !== 'stash' &&
                      !selectedItem.locked_to_slot && (
                        <Button
                          content="В шкаф (авто)"
                          disabled={!!busy}
                          onClick={() =>
                            act('move_to_stash', {
                              item_id: selectedItem.id,
                              auto: 1,
                            })
                          }
                        />
                      )}
                    {openContainer && openContainer.id !== selectedItem.id && (
                      <Button
                        content={`В «${openContainer.name}» (авто)`}
                        disabled={!!busy}
                        onClick={() =>
                          act('move_to_container', {
                            item_id: selectedItem.id,
                            parent_item_id: openContainer.id,
                            auto: 1,
                          })
                        }
                      />
                    )}
                  </Flex>
                </Stack.Item>
                <Stack.Item>
                  <Box color="#9ae6b4" fontSize="11px">
                    Нажмите на любую свободную клетку в схроне или в открытом
                    контейнере, чтобы положить предмет точно туда. Клавиша R
                    меняет поворот.
                  </Box>
                </Stack.Item>
              </Stack>
            ) : (
              <Box color="#a0aec0" fontSize="12px">
                Нажмите на любой предмет в экипировке, контейнере или схроне,
                чтобы выбрать и перенести его. Двойной клик по рюкзаку или
                разгрузке открывает их содержимое.
              </Box>
            )}
          </Section>
        </Stack.Item>

        <Stack.Item grow>
          <Stack fill>
            <Stack.Item width="340px">
              <Stack vertical fill>
                <Stack.Item>
                  <Section title={`Наёмник: ${mercenary_name}`}>
                    {renderEquipSlot('Спина (Рюкзак)', 'back', equippedBack)}
                    {renderEquipSlot('Разгрузка', 'rig', equippedRig)}
                    {renderEquipSlot(
                      'Защищённый контейнер (2×2)',
                      'secure',
                      equippedSecure,
                    )}
                  </Section>
                </Stack.Item>
                <Stack.Item grow>
                  <Section
                    fill
                    scrollable
                    title={
                      openContainer
                        ? `${openContainer.name} (${openContainer.inner_w}×${openContainer.inner_h})`
                        : 'Содержимое контейнера'
                    }
                    buttons={
                      openContainer && (
                        <>
                          {containerParent && (
                            <Button
                              content="Уровень выше"
                              onClick={() =>
                                setOpenContainerId(containerParent.id)
                              }
                            />
                          )}
                          <Button
                            content="Закрыть"
                            onClick={() => setOpenContainerId(null)}
                          />
                        </>
                      )
                    }
                  >
                    {openContainer ? (
                      <Box>
                        <GridView
                          width={openContainer.inner_w}
                          height={openContainer.inner_h}
                          cellSize={CONTAINER_CELL}
                          items={openContainerChildren}
                          selectedItem={selectedItem}
                          placeRotated={placeRotated}
                          onSelectItem={selectItem}
                          onOpenContainer={openContainerItem}
                          onPlaceAt={(x, y) => {
                            if (!selectedItem || busy) {
                              return;
                            }
                            act('move_to_container', {
                              item_id: selectedItem.id,
                              parent_item_id: openContainer.id,
                              x,
                              y,
                              rotated: placeRotated ? 1 : 0,
                            });
                          }}
                        />
                      </Box>
                    ) : (
                      <Box color="#718096" fontSize="12px">
                        Откройте рюкзак или разгрузку кнопкой «Открыть» (или
                        двойным кликом), чтобы увидеть их сетку и вложенные
                        предметы.
                      </Box>
                    )}
                  </Section>
                </Stack.Item>
              </Stack>
            </Stack.Item>

            <Stack.Item grow>
              <Section
                fill
                scrollable
                title={`Единый схрон (${stash_width}×${stash_height}) · v${stash_version}`}
                buttons={
                  <Button
                    content="Синхронизировать"
                    disabled={!!busy}
                    onClick={() => act('retry_load')}
                  />
                }
              >
                <GridView
                  width={stash_width}
                  height={stash_height}
                  cellSize={STASH_CELL}
                  items={stashItems}
                  selectedItem={selectedItem}
                  placeRotated={placeRotated}
                  onSelectItem={selectItem}
                  onOpenContainer={openContainerItem}
                  onPlaceAt={(x, y) => {
                    if (!selectedItem || busy) {
                      return;
                    }
                    act('move_to_stash', {
                      item_id: selectedItem.id,
                      x,
                      y,
                      rotated: placeRotated ? 1 : 0,
                    });
                  }}
                />
              </Section>
            </Stack.Item>
          </Stack>
        </Stack.Item>
      </Stack>
    );
  };

  return (
    <Window title={`EFA · ${locker_name || 'Схрон'}`} width={920} height={680}>
      <Window.Content>{renderBody()}</Window.Content>
    </Window>
  );
};

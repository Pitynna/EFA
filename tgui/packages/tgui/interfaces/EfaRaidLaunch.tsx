import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, Input, LabeledList, NoticeBox } from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftCardStyle, eftPanelStyle } from './efaTheme';

type RaidMapOption = {
  id: string;
  name: string;
  description: string;
  landmarks: string;
};

type SquadMember = {
  ckey: string;
  name: string;
  ready: BooleanLike;
  is_leader: BooleanLike;
};

type SquadState = {
  squad_id: number;
  leader_ckey: string;
  map_id: string;
  duration_seconds: number;
  preparing: BooleanLike;
  all_ready: BooleanLike;
  max_size: number;
  members: SquadMember[];
  invited_ckeys: string[];
};

type SquadInvite = {
  squad_id: number;
  leader_ckey: string;
  leader_name: string;
  map_id: string;
  member_count: number;
};

type EfaRaidLaunchData = {
  self_ckey: string;
  mercenary_name: string;
  equipped_back: string;
  equipped_rig: string;
  equipped_secure: string;
  quest_stash_count: number;
  has_last_report: BooleanLike;
  pending_crash_notice: BooleanLike;
  last_error: string | null;
  squad: SquadState | null;
  squad_invites: SquadInvite[];
  maps: RaidMapOption[];
};

export const EfaRaidLaunch = () => {
  const { act, data } = useBackend<EfaRaidLaunchData>();
  const {
    self_ckey = '',
    mercenary_name,
    equipped_back,
    equipped_rig,
    equipped_secure,
    quest_stash_count,
    has_last_report,
    pending_crash_notice,
    last_error,
    squad,
    squad_invites = [],
    maps = [],
  } = data;

  const [selectedMapId, setSelectedMapId] = useState<string>(
    squad?.map_id || maps[0]?.id || 'test_raid_neutral',
  );
  const [durationSec, setDurationSec] = useState<number>(
    squad?.duration_seconds || 3600,
  );
  const [inviteCkey, setInviteCkey] = useState<string>('');

  const activeMapId = squad ? squad.map_id : selectedMapId;
  const activeDuration = squad ? squad.duration_seconds : durationSec;
  const selectedMap = maps.find((m) => m.id === activeMapId) || maps[0] || null;
  const isLeader = !!squad && squad.leader_ckey === self_ckey;
  const selfMember = squad?.members.find((m) => m.ckey === self_ckey) || null;

  const handleSelectMap = (mapId: string) => {
    setSelectedMapId(mapId);
    if (isLeader) {
      act('squad_set_map', {
        map_id: mapId,
        duration_seconds: activeDuration,
      });
    }
  };

  const handleSelectDuration = (dur: number) => {
    setDurationSec(dur);
    if (isLeader) {
      act('squad_set_map', {
        map_id: activeMapId,
        duration_seconds: dur,
      });
    }
  };

  return (
    <Window title="EFA · Выход в рейд и отряд" width={620} height={660}>
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
      >
        {!!pending_crash_notice && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.gold,
            })}
          >
            <div style={{ fontSize: '12px', marginBottom: '8px' }}>
              <b style={{ color: EFT.gold }}>Откат после сбоя сервера:</b>{' '}
              незавершённый рейд отменён. Наёмник возвращён в убежище живым со
              снаряжением и защищённым контейнером на момент входа.
            </div>
            <Button content="Понятно" onClick={() => act('ack_crash_notice')} />
          </div>
        )}

        {last_error && (
          <div style={{ marginBottom: '10px' }}>
            <NoticeBox danger>{last_error}</NoticeBox>
          </div>
        )}

        {/* Loadout Summary */}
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
                letterSpacing: '0.6px',
                textTransform: 'uppercase',
              }}
            >
              Снаряжение: {mercenary_name}
            </span>
            {!!has_last_report && (
              <Button
                content="Отчёт прошлого рейда"
                onClick={() => act('view_last_report')}
              />
            )}
          </div>
          <LabeledList>
            <LabeledList.Item label="Рюкзак">{equipped_back}</LabeledList.Item>
            <LabeledList.Item label="Разгрузка">
              {equipped_rig}
            </LabeledList.Item>
            <LabeledList.Item label="Подсумок (2×2)">
              {equipped_secure}
            </LabeledList.Item>
            <LabeledList.Item label="Квестовые дома">
              {quest_stash_count} шт.
            </LabeledList.Item>
          </LabeledList>
        </div>

        {/* Squad Lobby */}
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
                fontSize: '11px',
                fontWeight: 700,
                color: EFT.textMuted,
                letterSpacing: '0.7px',
                textTransform: 'uppercase',
              }}
            >
              {squad
                ? `Отряд #${squad.squad_id} · ${squad.members.length} / ${squad.max_size}`
                : 'Кооперативный отряд (до 5 человек)'}
            </span>
            {squad ? (
              <Button
                content={isLeader ? 'Распустить отряд' : 'Выйти из отряда'}
                color="bad"
                onClick={() => act('squad_leave')}
              />
            ) : (
              <Button
                content="Создать отряд"
                color="good"
                onClick={() =>
                  act('squad_create', {
                    map_id: activeMapId,
                    duration_seconds: activeDuration,
                  })
                }
              />
            )}
          </div>

          {!squad && squad_invites.length > 0 && (
            <div>
              {squad_invites.map((inv) => (
                <div
                  key={inv.squad_id}
                  style={eftCardStyle(false, EFT.gold, {
                    marginBottom: '6px',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                  })}
                >
                  <div>
                    Приглашение от <b>{inv.leader_name}</b> ({inv.member_count}{' '}
                    уч.)
                  </div>
                  <div>
                    <Button
                      content="Принять"
                      color="good"
                      mr={0.5}
                      onClick={() =>
                        act('squad_accept', { squad_id: inv.squad_id })
                      }
                    />
                    <Button
                      content="Отклонить"
                      onClick={() =>
                        act('squad_decline', { squad_id: inv.squad_id })
                      }
                    />
                  </div>
                </div>
              ))}
            </div>
          )}

          {!squad && squad_invites.length === 0 && (
            <Box fontSize="11px" color={EFT.textDim}>
              Соберите отряд для совместной вылазки в одну копию локации или
              выйдите в одиночный рейд ниже.
            </Box>
          )}

          {squad && (
            <div>
              {squad.members.map((m) => (
                <div
                  key={m.ckey}
                  style={eftCardStyle(
                    false,
                    m.ready ? EFT.olive : EFT.borderBright,
                    {
                      marginBottom: '5px',
                      display: 'flex',
                      justifyContent: 'space-between',
                      alignItems: 'center',
                    },
                  )}
                >
                  <div>
                    <b>{m.name}</b>{' '}
                    <span style={{ color: EFT.textMuted, fontSize: '11px' }}>
                      ({m.ckey}
                      {m.is_leader ? ' · лидер' : ''})
                    </span>
                  </div>
                  <span
                    style={eftBadgeStyle(
                      m.ready ? EFT.olive : EFT.gold,
                      m.ready ? EFT.oliveBg : EFT.goldBg,
                    )}
                  >
                    {m.ready ? 'ГОТОВ' : 'ОЖИДАНИЕ'}
                  </span>
                </div>
              ))}

              {isLeader && (
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    marginTop: '8px',
                    marginBottom: '8px',
                  }}
                >
                  <div style={{ marginRight: '8px' }}>
                    <Input
                      value={inviteCkey}
                      placeholder="ckey друга"
                      width="190px"
                      onInput={(_, value) => setInviteCkey(value)}
                    />
                  </div>
                  <Button
                    content="Пригласить в отряд"
                    onClick={() => {
                      if (inviteCkey.trim()) {
                        act('squad_invite', { target_ckey: inviteCkey });
                        setInviteCkey('');
                      }
                    }}
                  />
                </div>
              )}

              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                  marginTop: '6px',
                }}
              >
                <Button
                  content={selfMember?.ready ? 'Снять готовность' : 'Готов'}
                  selected={!!selfMember?.ready}
                  onClick={() =>
                    act('squad_ready', { ready: selfMember?.ready ? 0 : 1 })
                  }
                />
                {isLeader && (
                  <Button
                    content="Запустить рейд отрядом"
                    color="good"
                    disabled={!squad.all_ready}
                    onClick={() => act('squad_launch')}
                  />
                )}
              </div>
            </div>
          )}
        </div>

        {/* Location Selection */}
        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              color: EFT.textMuted,
              letterSpacing: '0.7px',
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '5px',
            }}
          >
            Выбор локации и ориентиры выходов
          </div>
          <div style={{ marginBottom: '10px' }}>
            {maps.map((m) => (
              <Button
                key={m.id}
                content={m.name}
                selected={selectedMap?.id === m.id}
                disabled={!!squad && !isLeader}
                mr={0.75}
                mb={0.5}
                onClick={() => handleSelectMap(m.id)}
              />
            ))}
          </div>

          {selectedMap && (
            <div>
              <div
                style={{
                  fontSize: '12px',
                  color: EFT.text,
                  marginBottom: '8px',
                }}
              >
                {selectedMap.description}
              </div>
              <div style={eftCardStyle(false, EFT.gold)}>
                <div
                  style={{
                    fontSize: '10px',
                    fontWeight: 700,
                    color: EFT.gold,
                    textTransform: 'uppercase',
                    marginBottom: '4px',
                  }}
                >
                  Ориентиры выходов (в рейде видны только названия)
                </div>
                <div style={{ fontSize: '12px', color: EFT.text }}>
                  {selectedMap.landmarks}
                </div>
              </div>
            </div>
          )}
        </div>

        {/* Duration & Launch */}
        <div style={eftPanelStyle()}>
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
            }}
          >
            <div>
              <Button
                content="60 минут (стандарт)"
                selected={activeDuration === 3600}
                disabled={!!squad && !isLeader}
                mr={0.75}
                onClick={() => handleSelectDuration(3600)}
              />
              <Button
                content="2 минуты (тест)"
                selected={activeDuration === 120}
                disabled={!!squad && !isLeader}
                onClick={() => handleSelectDuration(120)}
              />
            </div>
            {!squad && (
              <Button
                content="ВЫЙТИ В РЕЙД"
                color="good"
                fontSize="13px"
                onClick={() =>
                  act('start_raid', {
                    map_id: activeMapId,
                    duration_seconds: activeDuration,
                  })
                }
              />
            )}
          </div>
        </div>
      </Window.Content>
    </Window>
  );
};

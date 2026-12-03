import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Flex,
  Input,
  LabeledList,
  NoticeBox,
  Section,
  Stack,
} from '../components';
import { Window } from '../layouts';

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
    <Window title="EFA · Выход в рейд и отряд" width={580} height={640}>
      <Window.Content scrollable>
        <Stack vertical fill>
          {!!pending_crash_notice && (
            <Stack.Item>
              <NoticeBox>
                <Stack vertical>
                  <Stack.Item>
                    <b>Откат после сбоя сервера:</b> незавершённый рейд был
                    отменён. Наёмник возвращён в убежище живым со снаряжением и
                    содержимым защищённого контейнера на момент входа (без
                    добычи того рейда).
                  </Stack.Item>
                  <Stack.Item>
                    <Button
                      content="Понятно"
                      onClick={() => act('ack_crash_notice')}
                    />
                  </Stack.Item>
                </Stack>
              </NoticeBox>
            </Stack.Item>
          )}

          {last_error && (
            <Stack.Item>
              <NoticeBox danger>{last_error}</NoticeBox>
            </Stack.Item>
          )}

          <Stack.Item>
            <Section
              title={`Снаряжение наёмника: ${mercenary_name}`}
              buttons={
                !!has_last_report && (
                  <Button
                    content="Отчёт прошлого рейда"
                    onClick={() => act('view_last_report')}
                  />
                )
              }
            >
              <LabeledList>
                <LabeledList.Item label="Спина (Рюкзак)">
                  {equipped_back}
                </LabeledList.Item>
                <LabeledList.Item label="Разгрузка">
                  {equipped_rig}
                </LabeledList.Item>
                <LabeledList.Item label="Защищённый (2×2)">
                  {equipped_secure}
                </LabeledList.Item>
                <LabeledList.Item label="Квестовые дома">
                  {quest_stash_count} шт.
                </LabeledList.Item>
              </LabeledList>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section
              title={
                squad
                  ? `Отряд #${squad.squad_id} (${squad.members.length}/${squad.max_size})`
                  : 'Кооперативный отряд (до 5 человек)'
              }
              buttons={
                squad ? (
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
                )
              }
            >
              {!squad && squad_invites.length > 0 && (
                <Stack vertical mb={1}>
                  {squad_invites.map((inv) => (
                    <Stack.Item key={inv.squad_id}>
                      <Flex justify="space-between" align="center">
                        <Box>
                          Приглашение от <b>{inv.leader_name}</b> (участников:{' '}
                          {inv.member_count})
                        </Box>
                        <Flex gap={1}>
                          <Button
                            content="Принять"
                            color="good"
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
                        </Flex>
                      </Flex>
                    </Stack.Item>
                  ))}
                </Stack>
              )}

              {!squad && squad_invites.length === 0 && (
                <Box color="#a0aec0" fontSize="12px">
                  Создайте отряд для совместного выхода в одну копию рейда или
                  используйте одиночный выход ниже.
                </Box>
              )}

              {squad && (
                <Stack vertical>
                  {squad.members.map((m) => (
                    <Stack.Item key={m.ckey}>
                      <Flex justify="space-between" align="center">
                        <Box>
                          <b>{m.name}</b>{' '}
                          <span style={{ color: '#a0aec0', fontSize: '11px' }}>
                            ({m.ckey}
                            {m.is_leader ? ' · лидер' : ''})
                          </span>
                        </Box>
                        <Box color={m.ready ? '#9ae6b4' : '#fbd38d'} bold>
                          {m.ready ? 'Готов' : 'Не готов'}
                        </Box>
                      </Flex>
                    </Stack.Item>
                  ))}

                  {isLeader && (
                    <Stack.Item>
                      <Flex gap={1} align="center" mt={0.5}>
                        <Input
                          value={inviteCkey}
                          placeholder="ckey друга"
                          width="180px"
                          onInput={(_, value) => setInviteCkey(value)}
                        />
                        <Button
                          content="Пригласить"
                          onClick={() => {
                            if (inviteCkey.trim()) {
                              act('squad_invite', { target_ckey: inviteCkey });
                              setInviteCkey('');
                            }
                          }}
                        />
                      </Flex>
                    </Stack.Item>
                  )}

                  <Stack.Item>
                    <Flex justify="space-between" align="center" mt={0.5}>
                      <Button
                        content={
                          selfMember?.ready ? 'Снять готовность' : 'Готов'
                        }
                        selected={!!selfMember?.ready}
                        onClick={() =>
                          act('squad_ready', {
                            ready: selfMember?.ready ? 0 : 1,
                          })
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
                    </Flex>
                  </Stack.Item>
                </Stack>
              )}
            </Section>
          </Stack.Item>

          <Stack.Item grow>
            <Section title="Выбор локации и ориентиры выходов">
              <Flex gap={1} mb={1.5} wrap>
                {maps.map((m) => (
                  <Button
                    key={m.id}
                    content={m.name}
                    selected={selectedMap?.id === m.id}
                    disabled={!!squad && !isLeader}
                    onClick={() => handleSelectMap(m.id)}
                  />
                ))}
              </Flex>

              {selectedMap && (
                <Stack vertical>
                  <Stack.Item>
                    <Box color="#cbd5e0">{selectedMap.description}</Box>
                  </Stack.Item>
                  <Stack.Item>
                    <Box
                      p={1}
                      style={{
                        backgroundColor: '#1b2430',
                        border: '1px solid #35475c',
                        borderRadius: '4px',
                      }}
                    >
                      <Box bold color="#90cdf4" mb={0.5}>
                        Ориентиры выходов (в рейде видны только названия):
                      </Box>
                      <Box color="#e2e8f0">{selectedMap.landmarks}</Box>
                    </Box>
                  </Stack.Item>
                </Stack>
              )}
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Длительность рейда и одиночный тест">
              <Flex gap={1} align="center" justify="space-between">
                <Flex gap={1}>
                  <Button
                    content="60 минут (стандарт)"
                    selected={activeDuration === 3600}
                    disabled={!!squad && !isLeader}
                    onClick={() => handleSelectDuration(3600)}
                  />
                  <Button
                    content="2 минуты (тест)"
                    selected={activeDuration === 120}
                    disabled={!!squad && !isLeader}
                    onClick={() => handleSelectDuration(120)}
                  />
                </Flex>
                {!squad && (
                  <Button
                    content="Выйти одному"
                    color="good"
                    fontSize="14px"
                    onClick={() =>
                      act('start_raid', {
                        map_id: activeMapId,
                        duration_seconds: activeDuration,
                      })
                    }
                  />
                )}
              </Flex>
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

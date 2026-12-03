import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Flex,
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

type EfaRaidLaunchData = {
  mercenary_name: string;
  equipped_back: string;
  equipped_rig: string;
  equipped_secure: string;
  quest_stash_count: number;
  has_last_report: BooleanLike;
  pending_crash_notice: BooleanLike;
  last_error: string | null;
  maps: RaidMapOption[];
};

export const EfaRaidLaunch = () => {
  const { act, data } = useBackend<EfaRaidLaunchData>();
  const {
    mercenary_name,
    equipped_back,
    equipped_rig,
    equipped_secure,
    quest_stash_count,
    has_last_report,
    pending_crash_notice,
    last_error,
    maps = [],
  } = data;

  const [selectedMapId, setSelectedMapId] = useState<string>(
    maps[0]?.id || 'test_raid_neutral',
  );
  const [durationSec, setDurationSec] = useState<number>(3600);

  const selectedMap =
    maps.find((m) => m.id === selectedMapId) || maps[0] || null;

  return (
    <Window title="EFA · Выход в рейд" width={540} height={520}>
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

          <Stack.Item grow>
            <Section title="Выбор локации и ориентиры выходов">
              <Flex gap={1} mb={1.5} wrap>
                {maps.map((m) => (
                  <Button
                    key={m.id}
                    content={m.name}
                    selected={selectedMap?.id === m.id}
                    onClick={() => setSelectedMapId(m.id)}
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
            <Section title="Длительность рейда">
              <Flex gap={1} align="center" justify="space-between">
                <Flex gap={1}>
                  <Button
                    content="60 минут (стандарт)"
                    selected={durationSec === 3600}
                    onClick={() => setDurationSec(3600)}
                  />
                  <Button
                    content="2 минуты (тест таймера)"
                    selected={durationSec === 120}
                    onClick={() => setDurationSec(120)}
                  />
                </Flex>
                <Button
                  content="Выйти в рейд"
                  color="good"
                  fontSize="14px"
                  onClick={() =>
                    act('start_raid', {
                      map_id: selectedMap?.id || 'test_raid_neutral',
                      duration_seconds: durationSec,
                    })
                  }
                />
              </Flex>
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

import { BooleanLike } from 'common/react';
import React from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Flex,
  NoticeBox,
  ProgressBar,
  Section,
  Stack,
} from '../components';
import { Window } from '../layouts';

type BodyZone = {
  id: string;
  name: string;
  hp: number;
  max_hp: number;
  fractured: BooleanLike;
  bleeding: BooleanLike;
  internal_bleeding: BooleanLike;
};

type EfaStatusData = {
  total_hp: number;
  max_total_hp: number;
  blood_ml: number;
  max_blood_ml: number;
  hand_stamina: number;
  leg_stamina: number;
  selected_target_zone: string;
  aiming: BooleanLike;
  can_aim: BooleanLike;
  quiet_walk: BooleanLike;
  prone: BooleanLike;
  at_home: BooleanLike;
  active_med_action: string;
  medkit_resource: number;
  splint_count: number;
  last_message: string | null;
  zones: BodyZone[];
};

const staminaColor = (val: number): string => {
  if (val <= 25) {
    return 'bad';
  }
  if (val <= 55) {
    return 'average';
  }
  return 'good';
};

export const EfaStatus = () => {
  const { act, data } = useBackend<EfaStatusData>();
  const {
    total_hp,
    max_total_hp,
    blood_ml,
    max_blood_ml,
    hand_stamina,
    leg_stamina,
    selected_target_zone,
    aiming,
    can_aim,
    quiet_walk,
    prone,
    at_home,
    active_med_action,
    medkit_resource,
    splint_count,
    last_message,
    zones = [],
  } = data;

  return (
    <Window title="EFA · Здоровье и выносливость" width={460} height={600}>
      <Window.Content scrollable>
        <Stack vertical>
          {last_message && (
            <Stack.Item>
              <NoticeBox>{last_message}</NoticeBox>
            </Stack.Item>
          )}

          <Stack.Item>
            <Section title="Выносливость и общие показатели">
              <Stack vertical>
                <Stack.Item>
                  <Box fontSize="12px" mb={0.25}>
                    Общее здоровье: <b>{total_hp}</b> / {max_total_hp}
                  </Box>
                  <ProgressBar
                    value={total_hp}
                    maxValue={max_total_hp || 1}
                    color={staminaColor(
                      Math.round((total_hp / (max_total_hp || 1)) * 100),
                    )}
                  />
                </Stack.Item>
                <Stack.Item>
                  <Box fontSize="12px" mb={0.25}>
                    Выносливость рук: <b>{hand_stamina}%</b>
                  </Box>
                  <ProgressBar
                    value={hand_stamina}
                    maxValue={100}
                    color={staminaColor(hand_stamina)}
                  />
                </Stack.Item>
                <Stack.Item>
                  <Box fontSize="12px" mb={0.25}>
                    Выносливость ног: <b>{leg_stamina}%</b>
                  </Box>
                  <ProgressBar
                    value={leg_stamina}
                    maxValue={100}
                    color={staminaColor(leg_stamina)}
                  />
                </Stack.Item>
                <Stack.Item>
                  <Box fontSize="12px" color="#feb2b2">
                    Кровь: <b>{blood_ml}</b> / {max_blood_ml} мл · Аптечка:{' '}
                    <b>{medkit_resource}</b> · Шины: <b>{splint_count}</b>
                  </Box>
                </Stack.Item>
              </Stack>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Положение и управление">
              <Flex gap={0.5} wrap>
                <Button
                  content={aiming ? 'Прицеливание: ВКЛ' : 'Прицеливание: ВЫКЛ'}
                  selected={!!aiming}
                  disabled={!can_aim}
                  onClick={() => act('toggle_aim')}
                />
                <Button
                  content={quiet_walk ? 'Тихий шаг: ВКЛ' : 'Тихий шаг: ВЫКЛ'}
                  selected={!!quiet_walk}
                  onClick={() => act('toggle_quiet')}
                />
                <Button
                  content={prone ? 'Положение: Лёжа' : 'Положение: Стоя'}
                  selected={!!prone}
                  onClick={() => act('toggle_prone')}
                />
                {!!at_home && (
                  <Button
                    content="Полное лечение дома"
                    color="good"
                    onClick={() => act('home_heal')}
                  />
                )}
                {active_med_action !== 'none' && (
                  <Button
                    content="Прервать лечение"
                    color="bad"
                    onClick={() => act('interrupt_med')}
                  />
                )}
              </Flex>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Кукла здоровья (клик выбирает зону прицеливания)">
              <Stack vertical>
                {zones.map((z) => {
                  const isTarget = selected_target_zone === z.id;
                  const pct = Math.round((z.hp / (z.max_hp || 1)) * 100);
                  return (
                    <Stack.Item key={z.id}>
                      <Box
                        p={0.75}
                        style={{
                          backgroundColor: isTarget ? '#253342' : '#191e24',
                          border: isTarget
                            ? '1px solid #f6e05e'
                            : '1px solid #2e3845',
                          borderRadius: '4px',
                        }}
                      >
                        <Flex justify="space-between" align="center" mb={0.5}>
                          <Button
                            content={`${z.name}: ${z.hp}/${z.max_hp}`}
                            selected={isTarget}
                            onClick={() => act('select_zone', { zone: z.id })}
                          />
                          <Flex gap={0.5}>
                            <Button
                              content="Аптечка"
                              disabled={z.hp >= z.max_hp && !z.bleeding}
                              onClick={() => act('heal_zone', { zone: z.id })}
                            />
                            <Button
                              content="Шина"
                              disabled={!z.fractured}
                              onClick={() => act('splint_zone', { zone: z.id })}
                            />
                          </Flex>
                        </Flex>
                        <ProgressBar
                          value={z.hp}
                          maxValue={z.max_hp || 1}
                          color={staminaColor(pct)}
                        />
                        {(!!z.fractured ||
                          !!z.bleeding ||
                          !!z.internal_bleeding) && (
                          <Box mt={0.5} fontSize="11px" color="#feb2b2">
                            {!!z.fractured && 'Перелом '}
                            {!!z.bleeding && 'Кровотечение '}
                            {!!z.internal_bleeding && 'Внутреннее кровотечение'}
                          </Box>
                        )}
                      </Box>
                    </Stack.Item>
                  );
                })}
              </Stack>
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

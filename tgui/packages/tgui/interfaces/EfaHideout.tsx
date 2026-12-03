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
  ProgressBar,
  Section,
  Stack,
} from '../components';
import { Window } from '../layouts';

type CraftOrder = {
  station_id: string;
  recipe_id: string;
  output_type_id: string;
  output_qty: number;
  duration_seconds: number;
  progress_seconds: number;
  requires_generator: BooleanLike;
  status: 'active' | 'ready';
};

type EfaHideoutData = {
  generator_running: BooleanLike;
  fuel_seconds: number;
  fuel_canisters_in_stash: number;
  bolts_in_stash: number;
  stash_upgrade_level: number;
  stash_width: number;
  stash_height: number;
  workbench_order: CraftOrder | null;
  hair_style: string;
  beard_style: string;
  eye_color: string;
  jacket_style: string;
  radio_volume: number;
  effects_volume: number;
  last_message: string | null;
  last_error: string | null;
};

const HAIR_OPTIONS = ['Короткая', 'Армейская', 'Длинная', 'Ирокез'];
const BEARD_OPTIONS = ['Без бороды', 'Щетина', 'Борода лесоруба', 'Усы'];
const EYE_OPTIONS = ['Карие', 'Серые', 'Зелёные', 'Голубые'];
const JACKET_OPTIONS = [
  'Полевая куртка (олива)',
  'Штормовка (тёмная)',
  'Бушлат (хаки)',
];

export const EfaHideout = () => {
  const { act, data } = useBackend<EfaHideoutData>();
  const {
    generator_running,
    fuel_seconds = 0,
    fuel_canisters_in_stash = 0,
    bolts_in_stash = 0,
    stash_upgrade_level = 1,
    stash_width = 12,
    stash_height = 50,
    workbench_order,
    hair_style = 'Короткая',
    beard_style = 'Без бороды',
    eye_color = 'Карие',
    jacket_style = 'Полевая куртка (олива)',
    radio_volume = 35,
    effects_volume = 85,
    last_message,
    last_error,
  } = data;

  const [resetPhrase, setResetPhrase] = useState<string>('');
  const [hair, setHair] = useState<string>(hair_style);
  const [beard, setBeard] = useState<string>(beard_style);
  const [eyes, setEyes] = useState<string>(eye_color);
  const [jacket, setJacket] = useState<string>(jacket_style);
  const [radioVol, setRadioVol] = useState<number>(radio_volume);
  const [fxVol, setFxVol] = useState<number>(effects_volume);
  const fuelMins = Math.floor(fuel_seconds / 60);

  return (
    <Window
      title="EFA · Убежище: генератор, внешность, звук и настройки"
      width={600}
      height={680}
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

          <Stack.Item>
            <Section
              title="Генератор убежища"
              buttons={
                <Button
                  content="Обновить время"
                  onClick={() => act('sync_time')}
                />
              }
            >
              <LabeledList>
                <LabeledList.Item label="Состояние">
                  {generator_running ? (
                    <Box color="#9ae6b4" bold>
                      Работает
                    </Box>
                  ) : (
                    <Box color="#feb2b2" bold>
                      Выключен
                    </Box>
                  )}
                </LabeledList.Item>
                <LabeledList.Item label="Топливо в баке">
                  {fuelMins} мин ({fuel_seconds} сек)
                </LabeledList.Item>
                <LabeledList.Item label="Канистр в схроне">
                  {fuel_canisters_in_stash} шт.
                </LabeledList.Item>
              </LabeledList>
              <Flex gap={1} mt={1}>
                <Button
                  content={
                    generator_running
                      ? 'Выключить генератор'
                      : 'Запустить генератор'
                  }
                  color={generator_running ? 'bad' : 'good'}
                  onClick={() => act('toggle_generator')}
                />
                <Button
                  content="Залить канистру (+60 мин)"
                  disabled={fuel_canisters_in_stash <= 0}
                  onClick={() => act('refuel')}
                />
              </Flex>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Стройка: расширение склада">
              <Box mb={1} color="#cbd5e0">
                Текущий уровень склада: <b>{stash_upgrade_level}</b> (
                {stash_width}×{stash_height} клеток). Болтов в схроне:{' '}
                <b>{bolts_in_stash}</b>.
              </Box>
              {stash_upgrade_level < 2 ? (
                <Button
                  content="Улучшить до ур. 2 (12×60) — списать 3 болта"
                  color="good"
                  disabled={bolts_in_stash < 3}
                  onClick={() => act('upgrade_stash')}
                />
              ) : (
                <Box color="#9ae6b4" bold>
                  Склад улучшен до уровня 2 (12×60 клеток).
                </Box>
              )}
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Производство на верстаке (1 заказ на станке)">
              {workbench_order ? (
                <Stack vertical>
                  <Stack.Item>
                    <Box>
                      Заказ: <b>Аптечка ИФАК (400)</b> —{' '}
                      {workbench_order.status === 'ready'
                        ? 'Готово к выдаче!'
                        : `${workbench_order.progress_seconds} / ${workbench_order.duration_seconds} сек.`}
                    </Box>
                    {!!workbench_order.requires_generator &&
                      !generator_running &&
                      workbench_order.status === 'active' && (
                        <Box fontSize="11px" color="#feb2b2">
                          На паузе: требуется работающий генератор.
                        </Box>
                      )}
                  </Stack.Item>
                  <Stack.Item>
                    <ProgressBar
                      value={workbench_order.progress_seconds}
                      maxValue={workbench_order.duration_seconds || 60}
                      color={
                        workbench_order.status === 'ready' ? 'good' : 'average'
                      }
                    />
                  </Stack.Item>
                  <Stack.Item>
                    <Button
                      content="Забрать готовую аптечку в схрон"
                      color="good"
                      disabled={workbench_order.status !== 'ready'}
                      onClick={() => act('claim_craft')}
                    />
                  </Stack.Item>
                </Stack>
              ) : (
                <Stack vertical>
                  <Stack.Item>
                    <Box color="#cbd5e0">
                      Рецепт: <b>Аптечка ИФАК (400)</b> · Требует 2 болта и
                      работающий генератор · 60 сек. (ускоряется временем в
                      рейде, готова к барахолке).
                    </Box>
                  </Stack.Item>
                  <Stack.Item>
                    <Button
                      content="Запустить производство (списать 2 болта)"
                      color="good"
                      disabled={bolts_in_stash < 2}
                      onClick={() => act('start_craft')}
                    />
                  </Stack.Item>
                </Stack>
              )}
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section
              title="Внешность наёмника (сохраняется при смерти) и микшер звука"
              buttons={
                <Button
                  content="Сохранить"
                  color="good"
                  onClick={() =>
                    act('save_appearance_audio', {
                      hair_style: hair,
                      beard_style: beard,
                      eye_color: eyes,
                      jacket_style: jacket,
                      radio_volume: radioVol,
                      effects_volume: fxVol,
                    })
                  }
                />
              }
            >
              <LabeledList>
                <LabeledList.Item label="Причёска">
                  <Flex gap={0.5} wrap>
                    {HAIR_OPTIONS.map((opt) => (
                      <Button
                        key={opt}
                        content={opt}
                        selected={hair === opt}
                        onClick={() => setHair(opt)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
                <LabeledList.Item label="Борода">
                  <Flex gap={0.5} wrap>
                    {BEARD_OPTIONS.map((opt) => (
                      <Button
                        key={opt}
                        content={opt}
                        selected={beard === opt}
                        onClick={() => setBeard(opt)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
                <LabeledList.Item label="Цвет глаз">
                  <Flex gap={0.5} wrap>
                    {EYE_OPTIONS.map((opt) => (
                      <Button
                        key={opt}
                        content={opt}
                        selected={eyes === opt}
                        onClick={() => setEyes(opt)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
                <LabeledList.Item label="Базовая куртка">
                  <Flex gap={0.5} wrap>
                    {JACKET_OPTIONS.map((opt) => (
                      <Button
                        key={opt}
                        content={opt}
                        selected={jacket === opt}
                        onClick={() => setJacket(opt)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
                <LabeledList.Item label={`Радио убежища (${radioVol}%)`}>
                  <Flex gap={0.5}>
                    {[0, 20, 35, 60, 100].map((v) => (
                      <Button
                        key={v}
                        content={`${v}%`}
                        selected={radioVol === v}
                        onClick={() => setRadioVol(v)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
                <LabeledList.Item label={`События/генератор (${fxVol}%)`}>
                  <Flex gap={0.5}>
                    {[40, 60, 85, 100].map((v) => (
                      <Button
                        key={v}
                        content={`${v}%`}
                        selected={fxVol === v}
                        onClick={() => setFxVol(v)}
                      />
                    ))}
                  </Flex>
                </LabeledList.Item>
              </LabeledList>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Настройки · Добровольный полный сброс прогресса EFA">
              <Box fontSize="12px" color="#feb2b2" mb={0.75}>
                Сброс стирает игровой прогресс вашего наёмника EFA (схрон,
                навыки, деньги, убежище, квесты). Аккаунт BYOND НЕ удаляется.
                Доступно только в убежище после закрытия всех объявлений на
                барахолке.
              </Box>
              <Flex gap={1} align="center">
                <Input
                  value={resetPhrase}
                  placeholder="Введите: СБРОСИТЬ ПРОГРЕСС EFA"
                  fluid
                  onInput={(_, value) => setResetPhrase(value)}
                />
                <Button
                  content="Сбросить"
                  color="bad"
                  disabled={resetPhrase.trim() !== 'СБРОСИТЬ ПРОГРЕСС EFA'}
                  onClick={() => {
                    act('voluntary_reset', { confirm_phrase: resetPhrase });
                    setResetPhrase('');
                  }}
                />
              </Flex>
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};

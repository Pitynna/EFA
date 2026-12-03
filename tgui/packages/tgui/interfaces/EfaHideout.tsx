import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Input,
  LabeledList,
  NoticeBox,
  ProgressBar,
} from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftPanelStyle } from './efaTheme';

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
      title="EFA · Убежище: генератор, стройка и настройки"
      width={620}
      height={680}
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
              fontSize: '12px',
            })}
          >
            {last_message}
          </div>
        )}

        {/* Generator */}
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
            <div>
              <span
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  letterSpacing: '0.7px',
                  color: EFT.gold,
                  textTransform: 'uppercase',
                  marginRight: '8px',
                }}
              >
                Генератор убежища
              </span>
              <span
                style={eftBadgeStyle(
                  generator_running ? EFT.olive : EFT.danger,
                  generator_running ? EFT.oliveBg : EFT.dangerBg,
                )}
              >
                {generator_running ? 'РАБОТАЕТ' : 'ВЫКЛЮЧЕН'}
              </span>
            </div>
            <Button content="Обновить время" onClick={() => act('sync_time')} />
          </div>

          <LabeledList>
            <LabeledList.Item label="Топливо в баке">
              {fuelMins} мин ({fuel_seconds} сек)
            </LabeledList.Item>
            <LabeledList.Item label="Канистр в схроне">
              {fuel_canisters_in_stash} шт.
            </LabeledList.Item>
          </LabeledList>

          <div style={{ marginTop: '10px' }}>
            <Button
              content={
                generator_running
                  ? 'Выключить генератор'
                  : 'Запустить генератор'
              }
              color={generator_running ? 'bad' : 'good'}
              mr={0.75}
              onClick={() => act('toggle_generator')}
            />
            <Button
              content="Залить канистру (+60 мин)"
              disabled={fuel_canisters_in_stash <= 0}
              onClick={() => act('refuel')}
            />
          </div>
        </div>

        {/* Stash Upgrade */}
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
            Стройка · Расширение склада
          </div>
          <div
            style={{
              fontSize: '12px',
              color: EFT.text,
              marginBottom: '8px',
            }}
          >
            Уровень склада: <b>{stash_upgrade_level}</b> ({stash_width}×
            {stash_height} клеток) · Болтов в схроне: <b>{bolts_in_stash}</b>
          </div>
          {stash_upgrade_level < 2 ? (
            <Button
              content="Улучшить до ур. 2 (12×60) — списать 3 болта"
              color="good"
              disabled={bolts_in_stash < 3}
              onClick={() => act('upgrade_stash')}
            />
          ) : (
            <Box color={EFT.olive} bold fontSize="12px">
              Склад улучшен до уровня 2 (12×60 клеток).
            </Box>
          )}
        </div>

        {/* Workbench Crafting */}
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
            Производство на верстаке (1 заказ на станок)
          </div>
          {workbench_order ? (
            <div>
              <div style={{ fontSize: '12px', marginBottom: '6px' }}>
                Заказ: <b>Аптечка ИФАК (400)</b> —{' '}
                {workbench_order.status === 'ready'
                  ? 'Готово к выдаче!'
                  : `${workbench_order.progress_seconds} / ${workbench_order.duration_seconds} сек.`}
              </div>
              {!!workbench_order.requires_generator &&
                !generator_running &&
                workbench_order.status === 'active' && (
                  <div
                    style={{
                      fontSize: '11px',
                      color: EFT.danger,
                      marginBottom: '6px',
                    }}
                  >
                    На паузе: требуется работающий генератор.
                  </div>
                )}
              <div style={{ marginBottom: '8px' }}>
                <ProgressBar
                  value={workbench_order.progress_seconds}
                  maxValue={workbench_order.duration_seconds || 60}
                  color={
                    workbench_order.status === 'ready' ? 'good' : 'average'
                  }
                />
              </div>
              <Button
                content="Забрать готовую аптечку в схрон"
                color="good"
                disabled={workbench_order.status !== 'ready'}
                onClick={() => act('claim_craft')}
              />
            </div>
          ) : (
            <div>
              <div
                style={{
                  fontSize: '12px',
                  color: EFT.textMuted,
                  marginBottom: '8px',
                }}
              >
                Рецепт: <b style={{ color: EFT.text }}>Аптечка ИФАК (400)</b> ·
                2 болта + генератор · 60 сек. (ускоряется рейдом, ★ барахолка).
              </div>
              <Button
                content="Запустить производство (списать 2 болта)"
                color="good"
                disabled={bolts_in_stash < 2}
                onClick={() => act('start_craft')}
              />
            </div>
          )}
        </div>

        {/* Appearance & Volume Mixer */}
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
                letterSpacing: '0.7px',
                color: EFT.gold,
                textTransform: 'uppercase',
              }}
            >
              Внешность (сохраняется при смерти) и микшер звука
            </span>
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
          </div>
          <LabeledList>
            <LabeledList.Item label="Причёска">
              {HAIR_OPTIONS.map((opt) => (
                <Button
                  key={opt}
                  content={opt}
                  selected={hair === opt}
                  mr={0.5}
                  mb={0.25}
                  onClick={() => setHair(opt)}
                />
              ))}
            </LabeledList.Item>
            <LabeledList.Item label="Борода">
              {BEARD_OPTIONS.map((opt) => (
                <Button
                  key={opt}
                  content={opt}
                  selected={beard === opt}
                  mr={0.5}
                  mb={0.25}
                  onClick={() => setBeard(opt)}
                />
              ))}
            </LabeledList.Item>
            <LabeledList.Item label="Цвет глаз">
              {EYE_OPTIONS.map((opt) => (
                <Button
                  key={opt}
                  content={opt}
                  selected={eyes === opt}
                  mr={0.5}
                  mb={0.25}
                  onClick={() => setEyes(opt)}
                />
              ))}
            </LabeledList.Item>
            <LabeledList.Item label="Куртка">
              {JACKET_OPTIONS.map((opt) => (
                <Button
                  key={opt}
                  content={opt}
                  selected={jacket === opt}
                  mr={0.5}
                  mb={0.25}
                  onClick={() => setJacket(opt)}
                />
              ))}
            </LabeledList.Item>
            <LabeledList.Item label={`Радио (${radioVol}%)`}>
              {[0, 20, 35, 60, 100].map((v) => (
                <Button
                  key={v}
                  content={`${v}%`}
                  selected={radioVol === v}
                  mr={0.5}
                  onClick={() => setRadioVol(v)}
                />
              ))}
            </LabeledList.Item>
            <LabeledList.Item label={`События (${fxVol}%)`}>
              {[40, 60, 85, 100].map((v) => (
                <Button
                  key={v}
                  content={`${v}%`}
                  selected={fxVol === v}
                  mr={0.5}
                  onClick={() => setFxVol(v)}
                />
              ))}
            </LabeledList.Item>
          </LabeledList>
        </div>

        {/* Voluntary Reset */}
        <div style={eftPanelStyle({ borderColor: EFT.danger })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.danger,
              textTransform: 'uppercase',
              marginBottom: '6px',
            }}
          >
            Настройки · Добровольный полный сброс прогресса EFA
          </div>
          <div
            style={{
              fontSize: '11px',
              color: EFT.textMuted,
              marginBottom: '8px',
            }}
          >
            Стирает игровой прогресс вашего наёмника EFA (схрон, навыки, деньги,
            квесты). Аккаунт BYOND НЕ удаляется. Доступно только в убежище после
            закрытия всех объявлений на барахолке.
          </div>
          <div style={{ display: 'flex', alignItems: 'center' }}>
            <div style={{ flex: 1, marginRight: '8px' }}>
              <Input
                value={resetPhrase}
                placeholder="Введите: СБРОСИТЬ ПРОГРЕСС EFA"
                fluid
                onInput={(_, value) => setResetPhrase(value)}
              />
            </div>
            <Button
              content="Сбросить"
              color="bad"
              disabled={resetPhrase.trim() !== 'СБРОСИТЬ ПРОГРЕСС EFA'}
              onClick={() => {
                act('voluntary_reset', { confirm_phrase: resetPhrase });
                setResetPhrase('');
              }}
            />
          </div>
        </div>
      </Window.Content>
    </Window>
  );
};

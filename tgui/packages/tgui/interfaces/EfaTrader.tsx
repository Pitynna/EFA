import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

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
  Tabs,
} from '../components';
import { Window } from '../layouts';

type QuestRow = {
  id: string;
  title: string;
  full_dialogue: string;
  brief: string;
  status: 'available' | 'accepted' | 'completed';
  progress_count: number;
  target_count: number;
  can_turn_in: BooleanLike;
  reward_rubles: number;
};

type ShopOffer = {
  id: string;
  name: string;
  price: number;
  unlocked: BooleanLike;
};

type SkillRow = {
  skill_id: string;
  is_field_skill: BooleanLike;
  level: number;
  xp: number;
  level_cost: number;
};

type DirectMessage = {
  id: number;
  sender_ckey: string;
  sender_name: string;
  recipient_ckey: string;
  body: string;
  is_read: BooleanLike;
  created_at: string;
  expires_at: string;
};

type EfaTraderData = {
  rubles: number;
  quests: QuestRow[];
  offers: ShopOffer[];
  skills: SkillRow[];
  direct_messages: DirectMessage[];
  self_ckey: string;
  last_message: string | null;
  last_error: string | null;
};

const SKILL_NAMES: Record<string, string> = {
  strength: 'Сила (полевой)',
  endurance: 'Выносливость (полевой)',
  search: 'Поиск добычи (полевой)',
  medicine: 'Медицина (полевой)',
  charisma: 'Харизма (домашний)',
  hideout_mgmt: 'Управление убежищем (домашний)',
  crafting: 'Производство (домашний)',
};

export const EfaTrader = () => {
  const { act, data } = useBackend<EfaTraderData>();
  const {
    rubles = 0,
    quests = [],
    offers = [],
    skills = [],
    direct_messages = [],
    self_ckey = '',
    last_message,
    last_error,
  } = data;

  const [tab, setTab] = useState<'quests' | 'shop' | 'skills' | 'messages'>(
    'quests',
  );
  const [recipientCkey, setRecipientCkey] = useState<string>('');
  const [msgBody, setMsgBody] = useState<string>('');

  return (
    <Window title="EFA · Ноутбук связи и Завхоз" width={660} height={580}>
      <Window.Content scrollable>
        <Stack vertical fill>
          <Stack.Item>
            <Flex justify="space-between" align="center" mb={1}>
              <Tabs>
                <Tabs.Tab
                  selected={tab === 'quests'}
                  onClick={() => setTab('quests')}
                >
                  Задания
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'shop'}
                  onClick={() => setTab('shop')}
                >
                  Торговля
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'skills'}
                  onClick={() => setTab('skills')}
                >
                  Навыки
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'messages'}
                  onClick={() => setTab('messages')}
                >
                  Сообщения ({direct_messages.length})
                </Tabs.Tab>
              </Tabs>
              <Box bold color="#f6e05e" fontSize="14px">
                Баланс: {rubles.toLocaleString('ru-RU')} ₽
              </Box>
            </Flex>
          </Stack.Item>

          {(last_error || last_message) && (
            <Stack.Item>
              {last_error ? (
                <NoticeBox danger>{last_error}</NoticeBox>
              ) : (
                <NoticeBox success>{last_message}</NoticeBox>
              )}
            </Stack.Item>
          )}

          {tab === 'quests' && (
            <Stack.Item grow>
              <Stack vertical>
                {quests.map((q) => (
                  <Stack.Item key={q.id}>
                    <Section
                      title={`${q.title} · ${q.progress_count} из ${q.target_count}`}
                      buttons={
                        <>
                          {q.status === 'available' && (
                            <Button
                              content="Принять задание"
                              color="good"
                              onClick={() =>
                                act('accept_quest', { quest_id: q.id })
                              }
                            />
                          )}
                          {q.status === 'accepted' && (
                            <Button
                              content="Сдать задание"
                              color="good"
                              disabled={!q.can_turn_in}
                              onClick={() =>
                                act('complete_quest', { quest_id: q.id })
                              }
                            />
                          )}
                          {q.status === 'completed' && (
                            <Box color="#9ae6b4" bold>
                              Выполнено
                            </Box>
                          )}
                        </>
                      }
                    >
                      <Box mb={1} color="#e2e8f0">
                        {q.status === 'available' ? q.full_dialogue : q.brief}
                      </Box>
                      <Box fontSize="12px" color="#a0aec0">
                        Награда:{' '}
                        <b>{q.reward_rubles.toLocaleString('ru-RU')} ₽</b>,
                        собранный АКСУ и постоянный доступ к покупке у Завхоза.
                      </Box>
                    </Section>
                  </Stack.Item>
                ))}
              </Stack>
            </Stack.Item>
          )}

          {tab === 'shop' && (
            <Stack.Item grow>
              <Section title="Ассортимент Завхоза (покупки без права барахолки)">
                <Stack vertical>
                  {offers.map((o) => (
                    <Stack.Item key={o.id}>
                      <Flex
                        justify="space-between"
                        align="center"
                        p={0.75}
                        style={{
                          backgroundColor: '#1a2028',
                          border: '1px solid #2d3748',
                          borderRadius: '4px',
                        }}
                      >
                        <Box>
                          <b>{o.name}</b>
                          {!o.unlocked && (
                            <Box fontSize="11px" color="#feb2b2">
                              Откроется после сдачи задания «Забытый журнал»
                            </Box>
                          )}
                        </Box>
                        <Flex gap={1} align="center">
                          <Box color="#f6e05e">
                            {o.price.toLocaleString('ru-RU')} ₽
                          </Box>
                          <Button
                            content="Купить"
                            disabled={!o.unlocked || rubles < o.price}
                            onClick={() => act('buy_offer', { offer_id: o.id })}
                          />
                        </Flex>
                      </Flex>
                    </Stack.Item>
                  ))}
                </Stack>
              </Section>
            </Stack.Item>
          )}

          {tab === 'skills' && (
            <Stack.Item grow>
              <Section title="Полевые (штраф −10% уровня при смерти) и домашние навыки">
                <Stack vertical>
                  {skills.map((s) => (
                    <Stack.Item key={s.skill_id}>
                      <Box mb={0.5}>
                        <Flex justify="space-between" fontSize="12px" mb={0.25}>
                          <span>{SKILL_NAMES[s.skill_id] || s.skill_id}</span>
                          <b>
                            Ур. {s.level} · {s.xp}/{s.level_cost}
                          </b>
                        </Flex>
                        <ProgressBar
                          value={s.xp}
                          maxValue={s.level_cost || 100}
                          color={s.is_field_skill ? 'good' : 'average'}
                        />
                      </Box>
                    </Stack.Item>
                  ))}
                </Stack>
              </Section>
            </Stack.Item>
          )}

          {tab === 'messages' && (
            <Stack.Item grow>
              <Stack vertical>
                <Stack.Item>
                  <Section title="Отправить личное сообщение (хранится 7 дней, доходит офлайн)">
                    <Flex gap={1} mb={0.75} align="center">
                      <Input
                        value={recipientCkey}
                        placeholder="ckey получателя"
                        width="160px"
                        onInput={(_, value) => setRecipientCkey(value)}
                      />
                      <Input
                        value={msgBody}
                        placeholder="Текст сообщения"
                        fluid
                        onInput={(_, value) => setMsgBody(value)}
                      />
                      <Button
                        content="Отправить"
                        color="good"
                        onClick={() => {
                          if (recipientCkey.trim() && msgBody.trim()) {
                            act('send_dm', {
                              recipient_ckey: recipientCkey,
                              body: msgBody,
                            });
                            setMsgBody('');
                          }
                        }}
                      />
                    </Flex>
                  </Section>
                </Stack.Item>
                <Stack.Item grow>
                  <Section title="Переписка (последние 7 дней)">
                    {direct_messages.length === 0 ? (
                      <Box color="#a0aec0" fontSize="12px">
                        Сообщений пока нет.
                      </Box>
                    ) : (
                      <Stack vertical>
                        {direct_messages.map((m) => (
                          <Stack.Item key={m.id}>
                            <Box
                              p={0.75}
                              style={{
                                backgroundColor:
                                  m.sender_ckey === self_ckey
                                    ? '#1a2a38'
                                    : '#1e242d',
                                border: '1px solid #2d3748',
                                borderRadius: '4px',
                              }}
                            >
                              <Flex
                                justify="space-between"
                                fontSize="11px"
                                color="#a0aec0"
                                mb={0.25}
                              >
                                <span>
                                  <b>{m.sender_name}</b> → {m.recipient_ckey}
                                </span>
                                <span>{m.created_at}</span>
                              </Flex>
                              <Box color="#edf2f7">{m.body}</Box>
                            </Box>
                          </Stack.Item>
                        ))}
                      </Stack>
                    )}
                  </Section>
                </Stack.Item>
              </Stack>
            </Stack.Item>
          )}
        </Stack>
      </Window.Content>
    </Window>
  );
};

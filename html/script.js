'use strict';

const $ = (id) => document.getElementById(id);

const SCREENS = ['list', 'create', 'spawn', 'delete'];
const PENDING_TIMEOUT = 45000; // longer than the server's own Discord and database timeouts

let view = null;
let genders = [];
let screen = 'list';
let chosen = null;
let pending = false;
let pendingTimer = null;

function post(name, data = {}) {
    if (typeof GetParentResourceName !== 'function') {
        return;
    }
    fetch(`https://${GetParentResourceName()}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(data)
    }).catch(() => {});
}

// Text from the server or other players only ever goes through textContent
function element(tag, className, text) {
    const node = document.createElement(tag);
    node.className = className;
    if (text !== undefined) {
        node.textContent = text;
    }
    return node;
}

function setMessage(text) {
    $('message').textContent = text || '';
    $('message').hidden = !text;
}

function updateButtons() {
    const full = view.slots.used >= view.slots.total;

    document.querySelectorAll('button').forEach((button) => {
        button.disabled = pending;
    });
    $('new').disabled = pending || full;
    $('new').textContent = full ? 'All slots in use' : 'New character';
    $('refresh').disabled = pending || view.slots.checking;
}

function setPending(value) {
    pending = value;
    clearTimeout(pendingTimer);
    if (value) {
        pendingTimer = setTimeout(() => {
            setPending(false);
            setMessage('No answer from the server. Try again.');
        }, PENDING_TIMEOUT);
    }
    updateButtons();
}

function request(name, data) {
    if (pending) {
        return;
    }
    setMessage('');
    setPending(true);
    post(name, data);
}

function findCharacter(id) {
    return view.characters.find((character) => character.characterId === id);
}

function fullName(character) {
    return `${character.firstName} ${character.lastName}`;
}

function genderLabel(value) {
    const gender = genders.find((entry) => entry.value === value);
    return gender ? gender.label : value;
}

function show(name) {
    screen = name;
    SCREENS.forEach((id) => {
        $(`screen-${id}`).hidden = id !== name;
    });

    if (name === 'create') {
        $('title').textContent = 'New character';
        $('firstName').focus();
    } else if (name === 'spawn') {
        $('title').textContent = fullName(findCharacter(chosen));
        renderSpawns();
    } else if (name === 'delete') {
        $('title').textContent = `Delete ${fullName(findCharacter(chosen))}?`;
        $('keep').focus();
    } else {
        $('title').textContent = 'Characters';
    }
    updateButtons();
}

function row(...children) {
    const button = element('button', 'row');
    button.type = 'button';
    button.append(...children);
    const item = document.createElement('li');
    item.append(button);
    return { item, button };
}

function renderCharacters() {
    $('characters').replaceChildren(...view.characters.map((character) => {
        const who = element('span', 'who');
        const detail = `${character.dateOfBirth}, ${genderLabel(character.gender)}`;
        who.append(
            element('span', 'name', fullName(character)),
            element('span', 'detail', character.locked ? 'Needs a paid slot' : detail)
        );

        const { item, button } = row(element('span', 'plate', character.characterId), who);
        button.addEventListener('click', () => {
            chosen = character.characterId;
            setMessage('');
            show('spawn');
        });
        return item;
    }));
    $('empty').hidden = view.characters.length > 0 || !view.available;
}

function renderSpawns() {
    const character = findCharacter(chosen);
    // A locked character can still be deleted, but not played
    const options = character.locked ? [] : view.spawns.map((spawn) => ({ id: spawn.id, label: spawn.label }));
    if (character.hasLast && !character.locked) {
        options.unshift({ id: 'last', label: 'Last location', detail: 'Continue where you left off' });
    }

    $('delete').hidden = !view.canDelete;
    $('spawns').replaceChildren(...options.map((option) => {
        const who = element('span', 'who');
        who.append(element('span', 'name', option.label));
        if (option.detail) {
            who.append(element('span', 'detail', option.detail));
        }
        const { item, button } = row(who);
        button.addEventListener('click', () => {
            request('select', { characterId: chosen, spawnId: option.id });
        });
        return item;
    }));
}

function renderGenders() {
    const checked = document.querySelector('input[name="gender"]:checked');
    $('genders').replaceChildren(...genders.map((gender) => {
        const input = document.createElement('input');
        input.type = 'radio';
        input.name = 'gender';
        input.value = gender.value;
        input.checked = Boolean(checked) && checked.value === gender.value;
        const label = document.createElement('label');
        label.append(input, element('span', '', gender.label));
        return label;
    }));
}

function renderSlots() {
    const { used, total, paid, checking, message, canRefresh } = view.slots;
    $('slots').textContent = `${used} of ${total} slots used`;
    $('slot-note').textContent = checking ? 'Checking paid slots' : message || (paid > 0 ? `${paid} paid` : '');
    $('refresh').hidden = !canRefresh;
}

function renderAop(aop) {
    $('aop-row').hidden = !aop;
    $('aop').textContent = aop || '';
}

// Sent when the selector opens, but also when only the slots changed: what the player is typing has to survive that
function open(data) {
    const isNew = !view || view.revision !== data.view.revision;
    view = data.view;
    genders = data.genders;
    $('selector').hidden = false;

    const { age, names } = view.rules;
    $('age-hint').textContent = `${age.min} to ${age.max} years old`;
    $('firstName').maxLength = names.maxLength;
    $('lastName').maxLength = names.maxLength;

    renderAop(data.aop);
    renderCharacters();
    renderGenders();
    renderSlots();
    $('screen-list').hidden = !view.available;

    if (isNew) {
        $('form').reset();
        chosen = null;
        setPending(false);
        show('list');
        setMessage(view.available ? view.notice : 'Your characters could not be loaded. Trying again shortly.');
        $('screen-list').hidden = !view.available;
    } else {
        if (!view.slots.checking) {
            setPending(false);
        }
        if (screen === 'spawn' && findCharacter(chosen)) {
            renderSpawns();
        } else if ((screen === 'spawn' || screen === 'delete') && !findCharacter(chosen)) {
            show('list');
        }
        updateButtons();
    }
}

function close() {
    setPending(false);
    $('selector').hidden = true;
    view = null;
}

function submit(event) {
    event.preventDefault();
    const gender = document.querySelector('input[name="gender"]:checked');
    const data = {
        firstName: $('firstName').value.trim(),
        lastName: $('lastName').value.trim(),
        dateOfBirth: $('dateOfBirth').value.trim(),
        gender: gender ? gender.value : ''
    };

    if (!data.firstName || !data.lastName || !data.dateOfBirth || !data.gender) {
        setMessage('Fill in every field.');
        return;
    }
    request('create', data);
}

function formatDate(event) {
    if (event.inputType && event.inputType.startsWith('delete')) {
        return;
    }
    const digits = event.target.value.replace(/\D/g, '').slice(0, 8);
    let text = digits.slice(0, 4);
    if (digits.length >= 4) {
        text += `-${digits.slice(4, 6)}`;
    }
    if (digits.length >= 6) {
        text += `-${digits.slice(6)}`;
    }
    event.target.value = text;
}

function back() {
    if (!pending && view && screen !== 'list') {
        setMessage('');
        show(screen === 'delete' ? 'spawn' : 'list');
    }
}

$('new').addEventListener('click', () => {
    setMessage('');
    show('create');
});
$('delete').addEventListener('click', () => {
    setMessage('');
    show('delete');
});
$('confirm-delete').addEventListener('click', () => request('delete', { characterId: chosen }));
$('refresh').addEventListener('click', () => request('refresh'));
$('form').addEventListener('submit', submit);
$('dateOfBirth').addEventListener('input', formatDate);
document.querySelectorAll('.back').forEach((button) => button.addEventListener('click', back));
document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') {
        back();
    }
});

window.addEventListener('message', ({ data }) => {
    if (data.action === 'open') {
        open(data);
    } else if (data.action === 'close' && view) {
        close();
    } else if (data.action === 'aop') {
        renderAop(data.aop);
    } else if (data.action === 'error' && view) {
        setPending(false);
        setMessage(data.message);
    }
});

post('ready');

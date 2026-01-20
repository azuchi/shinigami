#!/bin/bash
#
# This script fetches and runs a bitcoin transaction using Shinigami Script Engine.

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
BASE_DIR=$SCRIPT_DIR/..

# BIP activation heights (mainnet)
BIP_16_BLOCK_HEIGHT=173805  # P2SH
BIP_66_BLOCK_HEIGHT=363725  # Strict DER signatures
BIP_65_BLOCK_HEIGHT=388381  # CHECKLOCKTIMEVERIFY
BIP_112_BLOCK_HEIGHT=419328 # CHECKSEQUENCEVERIFY
BIP_141_BLOCK_HEIGHT=481824 # SegWit
BIP_341_BLOCK_HEIGHT=709632 # Taproot

TXID=$1

BLOCKSTREAM_API="https://blockstream.info/api"

# Input needed
# raw_transaction_hex: ByteArray,
# utxo_hints: Array<UTXO>
#  pub struct UTXO {
#    pub amount: i64,
#    pub pubkey_script: ByteArray,
#    pub block_height: i32,
#}

# Fetch the transaction
TX_JSON=$(curl -s "$BLOCKSTREAM_API/tx/$TXID")

# Validate response
if [ -z "$TX_JSON" ] || ! echo "$TX_JSON" | jq -e '.txid' > /dev/null 2>&1; then
    echo "Error: Could not fetch transaction $TXID"
    exit 1
fi

# Fetch raw transaction hex
RAW_TX_HEX=$(curl -s "$BLOCKSTREAM_API/tx/$TXID/hex")
RAW_TX_HEX="0x$RAW_TX_HEX"
# echo "RAW_TX_HEX: $RAW_TX_HEX"

RAW_TX_TEXT=$($SCRIPT_DIR/text_to_byte_array.sh $RAW_TX_HEX)
RAW_TX_INPUT=$(sed 's/^\[\(.*\)\]$/\1/' <<< $RAW_TX_TEXT)
# echo "RAW_TX_INPUT: $RAW_TX_INPUT"

# Get block height from transaction status
BLOCK_HEIGHT=$(echo $TX_JSON | jq -r '.status.block_height')
echo "BLOCK_HEIGHT: $BLOCK_HEIGHT"

# Get block version (fetch block info)
BLOCK_HASH=$(echo $TX_JSON | jq -r '.status.block_hash')
BLOCK_JSON=$(curl -s "$BLOCKSTREAM_API/block/$BLOCK_HASH")

# Validate block response
if [ -z "$BLOCK_JSON" ] || ! echo "$BLOCK_JSON" | jq -e '.id' > /dev/null 2>&1; then
    echo "Error: Could not fetch block $BLOCK_HASH"
    exit 1
fi

BLOCK_VERSION=$(echo $BLOCK_JSON | jq -r '.version')

# Check if this is a coinbase transaction
IS_COINBASE=$(echo $TX_JSON | jq -r '.vin[0].is_coinbase')

if [ "$IS_COINBASE" = "true" ]; then
    echo "Detected coinbase transaction"
    FLAGS=""  # Empty flags for coinbase
else
    # Initialize empty flags string
    FLAGS=""

    # BIP16 (P2SH)
    if [ $BLOCK_HEIGHT -ge $BIP_16_BLOCK_HEIGHT ]; then
        FLAGS="P2SH"
    fi

    # BIP66 (Strict DER signatures)
    if [ $BLOCK_VERSION -ge 3 ] && [ $BLOCK_HEIGHT -ge $BIP_66_BLOCK_HEIGHT ]; then
        [ -n "$FLAGS" ] && FLAGS="$FLAGS,"
        FLAGS="${FLAGS}DERSIG"
    fi

    # BIP65 (CHECKLOCKTIMEVERIFY)
    if [ $BLOCK_VERSION -ge 4 ] && [ $BLOCK_HEIGHT -ge $BIP_65_BLOCK_HEIGHT ]; then
        [ -n "$FLAGS" ] && FLAGS="$FLAGS,"
        FLAGS="${FLAGS}CHECKLOCKTIMEVERIFY"
    fi

    # BIP112 (CHECKSEQUENCEVERIFY)
    if [ $BLOCK_HEIGHT -ge $BIP_112_BLOCK_HEIGHT ]; then
        [ -n "$FLAGS" ] && FLAGS="$FLAGS,"
        FLAGS="${FLAGS}CHECKSEQUENCEVERIFY"
    fi

    # BIP141 (SegWit)
    if [ $BLOCK_HEIGHT -ge $BIP_141_BLOCK_HEIGHT ]; then
        [ -n "$FLAGS" ] && FLAGS="$FLAGS,"
        FLAGS="${FLAGS}WITNESS"
        FLAGS="${FLAGS},NULLDUMMY"
    fi

    # BIP341 (Taproot)
    if [ $BLOCK_HEIGHT -ge $BIP_341_BLOCK_HEIGHT ]; then
        [ -n "$FLAGS" ] && FLAGS="$FLAGS,"
        FLAGS="${FLAGS}TAPROOT"
    fi
fi

echo "Transaction type: $([ "$IS_COINBASE" = "true" ] && echo 'Coinbase' || echo 'Regular')"
echo "Block height: $BLOCK_HEIGHT"
echo "Script flags: $FLAGS"

if [ "$IS_COINBASE" = "true" ]; then
    echo "Setting up empty UTXO list for coinbase transaction"
    UTXOS=""
else
    UTXOS=""
    # Blockstream API includes prevout info directly in vin
    VINS=$(echo $TX_JSON | jq -c '.vin[]')

    while IFS= read -r vin; do
        AMOUNT=$(echo $vin | jq -r '.prevout.value')
        PUBKEY_SCRIPT=$(echo $vin | jq -r '.prevout.scriptpubkey')
        PUBKEY_SCRIPT="0x$PUBKEY_SCRIPT"

        PUBKEY_SCRIPT_TEXT=$($SCRIPT_DIR/text_to_byte_array.sh $PUBKEY_SCRIPT)
        PUBKEY_SCRIPT_INPUT=$(sed 's/^\[\(.*\)\]$/\1/' <<< $PUBKEY_SCRIPT_TEXT)

        if [ -n "$UTXOS" ]; then
            UTXOS="$UTXOS,"
        fi
        # UTXO fields are flattened: amount, pubkey_script (data, pending_word, pending_word_len), block_height
        UTXOS="$UTXOS$AMOUNT,$PUBKEY_SCRIPT_INPUT,$BLOCK_HEIGHT"
    done <<< "$VINS"
fi

FLAGS_TEXT=$($SCRIPT_DIR/text_to_byte_array.sh "$FLAGS")
FLAGS_INPUT=$(sed 's/^\[\(.*\)\]$/\1/' <<< $FLAGS_TEXT)

# Convert txid to u256 (low, high)
# txid is 32 bytes (64 hex chars), need to split into two u128 values
# Note: Bitcoin txids are displayed in reverse byte order
TXID_REVERSED=$(echo $TXID | fold -w2 | tac | tr -d '\n')
TXID_UPPER=$(echo $TXID_REVERSED | tr '[:lower:]' '[:upper:]')
TXID_HIGH=$(echo "ibase=16; ${TXID_UPPER:0:32}" | bc | tr -d '\\\n')
TXID_LOW=$(echo "ibase=16; ${TXID_UPPER:32:32}" | bc | tr -d '\\\n')

JOINED_INPUT="[$RAW_TX_INPUT,[$UTXOS],$FLAGS_INPUT,$TXID_LOW,$TXID_HIGH]"
# echo "JOINED_INPUT: $JOINED_INPUT"

echo "scarb cairo-run --package shinigami_cmds --function run_raw_transaction \"$JOINED_INPUT\""
scarb cairo-run --package shinigami_cmds --function run_raw_transaction $JOINED_INPUT
# TODO: Error checking
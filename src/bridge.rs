#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    String(String),
    Uint8List(Vec<u8>),
    Int32List(Vec<i32>),
    Int64List(Vec<i64>),
    Float64List(Vec<f64>),
    List(Vec<Value>),
    Map(Vec<(Value, Value)>),
}

impl Value {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Value::String(s) => Some(s),
            _ => None,
        }
    }

    pub fn as_i64(&self) -> Option<i64> {
        match self {
            Value::Int(i) => Some(*i),
            _ => None,
        }
    }

    pub fn as_f64(&self) -> Option<f64> {
        match self {
            Value::Float(f) => Some(*f),
            Value::Int(i) => Some(*i as f64),
            _ => None,
        }
    }

    pub fn as_bool(&self) -> Option<bool> {
        match self {
            Value::Bool(b) => Some(*b),
            _ => None,
        }
    }

    pub fn as_list(&self) -> Option<&[Value]> {
        match self {
            Value::List(l) => Some(l),
            _ => None,
        }
    }

    pub fn get_map_value(&self, key: &str) -> Option<&Value> {
        match self {
            Value::Map(entries) => {
                for (k, v) in entries {
                    if let Value::String(k_str) = k {
                        if k_str == key {
                            return Some(v);
                        }
                    }
                }
                None
            }
            _ => None,
        }
    }
}

pub struct StandardMessageCodec;

const VALUE_NULL: u8 = 0;
const VALUE_TRUE: u8 = 1;
const VALUE_FALSE: u8 = 2;
const VALUE_INT32: u8 = 3;
const VALUE_INT64: u8 = 4;
const _VALUE_LARGE_INT: u8 = 5;
const VALUE_FLOAT64: u8 = 6;
const VALUE_STRING: u8 = 7;
const VALUE_UINT8_LIST: u8 = 8;
const VALUE_INT32_LIST: u8 = 9;
const VALUE_INT64_LIST: u8 = 10;
const VALUE_FLOAT64_LIST: u8 = 11;
const VALUE_LIST: u8 = 12;
const VALUE_MAP: u8 = 13;
const _VALUE_FLOAT32_LIST: u8 = 14;

impl StandardMessageCodec {
    pub fn write_size(buffer: &mut Vec<u8>, size: usize) {
        if size < 254 {
            buffer.push(size as u8);
        } else if size <= 0xffff {
            buffer.push(254);
            buffer.extend_from_slice(&(size as u16).to_le_bytes());
        } else {
            buffer.push(255);
            buffer.extend_from_slice(&(size as u32).to_le_bytes());
        }
    }

    pub fn read_size(buffer: &[u8], offset: &mut usize) -> Result<usize, String> {
        if *offset >= buffer.len() {
            return Err("Unexpected end of buffer while reading size".into());
        }
        let b = buffer[*offset];
        *offset += 1;
        if b < 254 {
            Ok(b as usize)
        } else if b == 254 {
            if *offset + 2 > buffer.len() {
                return Err("Unexpected end of buffer reading 16-bit size".into());
            }
            let val = u16::from_le_bytes([buffer[*offset], buffer[*offset + 1]]);
            *offset += 2;
            Ok(val as usize)
        } else {
            if *offset + 4 > buffer.len() {
                return Err("Unexpected end of buffer reading 32-bit size".into());
            }
            let val = u32::from_le_bytes([
                buffer[*offset],
                buffer[*offset + 1],
                buffer[*offset + 2],
                buffer[*offset + 3],
            ]);
            *offset += 4;
            Ok(val as usize)
        }
    }

    fn align(buffer: &mut Vec<u8>, alignment: usize) {
        let rem = buffer.len() % alignment;
        if rem != 0 {
            buffer.resize(buffer.len() + (alignment - rem), 0);
        }
    }

    fn read_align(_buffer: &[u8], offset: &mut usize, alignment: usize) {
        let rem = *offset % alignment;
        if rem != 0 {
            *offset += alignment - rem;
        }
    }

    pub fn encode_value(val: &Value, buffer: &mut Vec<u8>) {
        match val {
            Value::Null => buffer.push(VALUE_NULL),
            Value::Bool(true) => buffer.push(VALUE_TRUE),
            Value::Bool(false) => buffer.push(VALUE_FALSE),
            Value::Int(i) => {
                if *i >= i32::MIN as i64 && *i <= i32::MAX as i64 {
                    buffer.push(VALUE_INT32);
                    buffer.extend_from_slice(&(*i as i32).to_le_bytes());
                } else {
                    buffer.push(VALUE_INT64);
                    buffer.extend_from_slice(&i.to_le_bytes());
                }
            }
            Value::Float(f) => {
                buffer.push(VALUE_FLOAT64);
                Self::align(buffer, 8);
                buffer.extend_from_slice(&f.to_le_bytes());
            }
            Value::String(s) => {
                buffer.push(VALUE_STRING);
                let bytes = s.as_bytes();
                Self::write_size(buffer, bytes.len());
                buffer.extend_from_slice(bytes);
            }
            Value::Uint8List(data) => {
                buffer.push(VALUE_UINT8_LIST);
                Self::write_size(buffer, data.len());
                buffer.extend_from_slice(data);
            }
            Value::Int32List(data) => {
                buffer.push(VALUE_INT32_LIST);
                Self::write_size(buffer, data.len());
                Self::align(buffer, 4);
                for &item in data {
                    buffer.extend_from_slice(&item.to_le_bytes());
                }
            }
            Value::Int64List(data) => {
                buffer.push(VALUE_INT64_LIST);
                Self::write_size(buffer, data.len());
                Self::align(buffer, 8);
                for &item in data {
                    buffer.extend_from_slice(&item.to_le_bytes());
                }
            }
            Value::Float64List(data) => {
                buffer.push(VALUE_FLOAT64_LIST);
                Self::write_size(buffer, data.len());
                Self::align(buffer, 8);
                for &item in data {
                    buffer.extend_from_slice(&item.to_le_bytes());
                }
            }
            Value::List(list) => {
                buffer.push(VALUE_LIST);
                Self::write_size(buffer, list.len());
                for item in list {
                    Self::encode_value(item, buffer);
                }
            }
            Value::Map(entries) => {
                buffer.push(VALUE_MAP);
                Self::write_size(buffer, entries.len());
                for (k, v) in entries {
                    Self::encode_value(k, buffer);
                    Self::encode_value(v, buffer);
                }
            }
        }
    }

    pub fn decode_value(buffer: &[u8], offset: &mut usize) -> Result<Value, String> {
        if *offset >= buffer.len() {
            return Err("Unexpected end of buffer reading type".into());
        }
        let type_tag = buffer[*offset];
        *offset += 1;
        match type_tag {
            VALUE_NULL => Ok(Value::Null),
            VALUE_TRUE => Ok(Value::Bool(true)),
            VALUE_FALSE => Ok(Value::Bool(false)),
            VALUE_INT32 => {
                if *offset + 4 > buffer.len() {
                    return Err("Buffer underflow reading int32".into());
                }
                let val = i32::from_le_bytes(buffer[*offset..*offset + 4].try_into().unwrap());
                *offset += 4;
                Ok(Value::Int(val as i64))
            }
            VALUE_INT64 => {
                if *offset + 8 > buffer.len() {
                    return Err("Buffer underflow reading int64".into());
                }
                let val = i64::from_le_bytes(buffer[*offset..*offset + 8].try_into().unwrap());
                *offset += 8;
                Ok(Value::Int(val))
            }
            VALUE_FLOAT64 => {
                Self::read_align(buffer, offset, 8);
                if *offset + 8 > buffer.len() {
                    return Err("Buffer underflow reading float64".into());
                }
                let val = f64::from_le_bytes(buffer[*offset..*offset + 8].try_into().unwrap());
                *offset += 8;
                Ok(Value::Float(val))
            }
            VALUE_STRING => {
                let len = Self::read_size(buffer, offset)?;
                if *offset + len > buffer.len() {
                    return Err("Buffer underflow reading string".into());
                }
                let s = std::str::from_utf8(&buffer[*offset..*offset + len])
                    .map_err(|e| e.to_string())?
                    .to_string();
                *offset += len;
                Ok(Value::String(s))
            }
            VALUE_UINT8_LIST => {
                let len = Self::read_size(buffer, offset)?;
                if *offset + len > buffer.len() {
                    return Err("Buffer underflow reading uint8list".into());
                }
                let data = buffer[*offset..*offset + len].to_vec();
                *offset += len;
                Ok(Value::Uint8List(data))
            }
            VALUE_INT32_LIST => {
                let count = Self::read_size(buffer, offset)?;
                Self::read_align(buffer, offset, 4);
                let byte_len = count * 4;
                if *offset + byte_len > buffer.len() {
                    return Err("Buffer underflow reading int32list".into());
                }
                let mut data = Vec::with_capacity(count);
                for i in 0..count {
                    let start = *offset + i * 4;
                    let val = i32::from_le_bytes(buffer[start..start + 4].try_into().unwrap());
                    data.push(val);
                }
                *offset += byte_len;
                Ok(Value::Int32List(data))
            }
            VALUE_INT64_LIST => {
                let count = Self::read_size(buffer, offset)?;
                Self::read_align(buffer, offset, 8);
                let byte_len = count * 8;
                if *offset + byte_len > buffer.len() {
                    return Err("Buffer underflow reading int64list".into());
                }
                let mut data = Vec::with_capacity(count);
                for i in 0..count {
                    let start = *offset + i * 8;
                    let val = i64::from_le_bytes(buffer[start..start + 8].try_into().unwrap());
                    data.push(val);
                }
                *offset += byte_len;
                Ok(Value::Int64List(data))
            }
            VALUE_FLOAT64_LIST => {
                let count = Self::read_size(buffer, offset)?;
                Self::read_align(buffer, offset, 8);
                let byte_len = count * 8;
                if *offset + byte_len > buffer.len() {
                    return Err("Buffer underflow reading float64list".into());
                }
                let mut data = Vec::with_capacity(count);
                for i in 0..count {
                    let start = *offset + i * 8;
                    let val = f64::from_le_bytes(buffer[start..start + 8].try_into().unwrap());
                    data.push(val);
                }
                *offset += byte_len;
                Ok(Value::Float64List(data))
            }
            VALUE_LIST => {
                let count = Self::read_size(buffer, offset)?;
                let mut list = Vec::with_capacity(count);
                for _ in 0..count {
                    list.push(Self::decode_value(buffer, offset)?);
                }
                Ok(Value::List(list))
            }
            VALUE_MAP => {
                let count = Self::read_size(buffer, offset)?;
                let mut entries = Vec::with_capacity(count);
                for _ in 0..count {
                    let key = Self::decode_value(buffer, offset)?;
                    let val = Self::decode_value(buffer, offset)?;
                    entries.push((key, val));
                }
                Ok(Value::Map(entries))
            }
            other => Err(format!("Unsupported type tag: {}", other)),
        }
    }
}

#[derive(Debug)]
pub struct MethodCall {
    pub method: String,
    pub args: Value,
}

pub struct StandardMethodCodec;

impl StandardMethodCodec {
    pub fn decode_method_call(data: &[u8]) -> Result<MethodCall, String> {
        let mut offset = 0;
        let method_val = StandardMessageCodec::decode_value(data, &mut offset)?;
        let method = match method_val {
            Value::String(s) => s,
            _ => return Err("Expected method name to be string".into()),
        };
        let args = if offset < data.len() {
            StandardMessageCodec::decode_value(data, &mut offset)?
        } else {
            Value::Null
        };
        Ok(MethodCall { method, args })
    }

    pub fn encode_success_envelope(result: &Value) -> Vec<u8> {
        let mut buffer = Vec::new();
        buffer.push(0); // success flag
        StandardMessageCodec::encode_value(result, &mut buffer);
        buffer
    }

    pub fn encode_error_envelope(code: &str, message: &str, details: &Value) -> Vec<u8> {
        let mut buffer = Vec::new();
        buffer.push(1); // error flag
        StandardMessageCodec::encode_value(&Value::String(code.to_string()), &mut buffer);
        StandardMessageCodec::encode_value(&Value::String(message.to_string()), &mut buffer);
        StandardMessageCodec::encode_value(details, &mut buffer);
        buffer
    }

    pub fn encode_method_call(method: &str, args: &Value) -> Vec<u8> {
        let mut buffer = Vec::new();
        StandardMessageCodec::encode_value(&Value::String(method.to_string()), &mut buffer);
        StandardMessageCodec::encode_value(args, &mut buffer);
        buffer
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_codec_primitives() {
        let mut buf = Vec::new();
        StandardMessageCodec::encode_value(&Value::String("hello".into()), &mut buf);
        let mut offset = 0;
        let decoded = StandardMessageCodec::decode_value(&buf, &mut offset).unwrap();
        assert_eq!(decoded, Value::String("hello".into()));

        buf.clear();
        StandardMessageCodec::encode_value(&Value::Int(42), &mut buf);
        offset = 0;
        let decoded = StandardMessageCodec::decode_value(&buf, &mut offset).unwrap();
        assert_eq!(decoded, Value::Int(42));

        buf.clear();
        StandardMessageCodec::encode_value(&Value::Float(3.14159), &mut buf);
        offset = 0;
        let decoded = StandardMessageCodec::decode_value(&buf, &mut offset).unwrap();
        assert_eq!(decoded, Value::Float(3.14159));
    }

    #[test]
    fn test_method_call() {
        let call = MethodCall {
            method: "createLayerSurface".into(),
            args: Value::Map(vec![
                (Value::String("layer".into()), Value::Int(2)),
                (Value::String("namespace".into()), Value::String("shellhost-topbar".into())),
            ]),
        };
        let encoded = StandardMethodCodec::encode_method_call(&call.method, &call.args);
        let decoded = StandardMethodCodec::decode_method_call(&encoded).unwrap();
        assert_eq!(decoded.method, "createLayerSurface");
        assert_eq!(decoded.args.get_map_value("layer"), Some(&Value::Int(2)));
        assert_eq!(
            decoded.args.get_map_value("namespace"),
            Some(&Value::String("shellhost-topbar".into()))
        );
    }
}
